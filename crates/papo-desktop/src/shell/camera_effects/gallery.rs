//! Decode one picture at a time and keep only its thumbnail. The SDK owns the originals.

use super::{Choice, Failure, Picture};
use papo_sdk::{CameraBackground, CameraImageId, ClientHandle, MAX_CAMERA_IMAGE_BYTES};
use rune::Pixels;
use std::{io::Read, path::PathBuf};

fn thumbnail(background: &CameraBackground) -> Option<Pixels> {
    let photo = papo_call::camera_background_thumbnail(background)?;
    let pixels = Pixels::new();
    pixels.set(photo.width(), photo.height(), photo.into_raw());
    Some(pixels)
}

/// Before the gallery existed the active image was the only stored copy. Only consider
/// it once, before publishing the initial selection, never on a subsequent gallery read.
pub(super) async fn keep_original(
    client: &ClientHandle,
    background: CameraBackground,
) -> Result<(), Failure> {
    let CameraBackground::Custom(bytes) = background else {
        return Ok(());
    };
    if bytes.is_empty() {
        return Ok(());
    }
    let original = CameraBackground::Custom(bytes.clone());
    let valid = tokio::task::spawn_blocking(move || thumbnail(&original).is_some())
        .await
        .map_err(|_| Failure::Read)?;
    if valid {
        client
            .save_camera_image(bytes)
            .await
            .map_err(|_| Failure::Save)?
            .ok_or(Failure::Full)?;
    }
    Ok(())
}

pub(super) async fn load(client: ClientHandle) -> Result<Vec<Picture>, Failure> {
    let mut pictures = tokio::task::spawn_blocking(|| {
        vec![
            Picture {
                choice: Choice::Hills,
                pixels: thumbnail(&CameraBackground::Hills),
            },
            Picture {
                choice: Choice::Dusk,
                pixels: thumbnail(&CameraBackground::Dusk),
            },
        ]
    })
    .await
    .map_err(|_| Failure::Read)?;
    for id in client
        .saved_camera_images()
        .await
        .map_err(|_| Failure::Save)?
    {
        let image = client
            .saved_camera_image(id)
            .await
            .map_err(|_| Failure::Save)?;
        let pixels = tokio::task::spawn_blocking(move || {
            image.and_then(|bytes| thumbnail(&CameraBackground::Custom(bytes)))
        })
        .await
        .map_err(|_| Failure::Read)?;
        // A damaged copy still needs a removal button so it cannot take a slot forever.
        pictures.push(Picture {
            choice: Choice::Saved(id),
            pixels,
        });
    }
    Ok(pictures)
}

pub(super) async fn import(
    client: ClientHandle,
    path: PathBuf,
) -> Result<(CameraBackground, Picture), Failure> {
    let (background, pixels) = tokio::task::spawn_blocking(move || {
        let file = std::fs::File::open(path).ok()?;
        let mut bytes = Vec::new();
        file.take(MAX_CAMERA_IMAGE_BYTES as u64 + 1)
            .read_to_end(&mut bytes)
            .ok()?;
        if !(1..=MAX_CAMERA_IMAGE_BYTES).contains(&bytes.len()) {
            return None;
        }
        let background = CameraBackground::Custom(bytes.into());
        let pixels = thumbnail(&background)?;
        Some((background, pixels))
    })
    .await
    .ok()
    .flatten()
    .ok_or(Failure::Read)?;
    let CameraBackground::Custom(bytes) = &background else {
        return Err(Failure::Read);
    };
    let id: CameraImageId = client
        .save_camera_image(bytes.clone())
        .await
        .map_err(|_| Failure::Save)?
        .ok_or(Failure::Full)?;
    Ok((
        background,
        Picture {
            choice: Choice::Saved(id),
            pixels: Some(pixels),
        },
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use papo_sdk::{Client, ClientConfig, DataRoot, secret::test_store::ScriptedSecretStore};
    use std::sync::Arc;

    #[test]
    fn imported_images_are_local_copies_and_invalid_files_never_take_a_slot() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("background.png");
        let client = Client::open(
            DataRoot::new(dir.path().join("profile")),
            Arc::new(ScriptedSecretStore::default()),
            ClientConfig::default(),
        )
        .unwrap();
        let handle = client.handle();
        image::RgbImage::new(24, 12).save(&path).unwrap();
        let (background, original) = client
            .block_on(import(handle.clone(), path.clone()))
            .unwrap()
            .unwrap();
        std::fs::write(&path, b"invalid").unwrap();
        assert!(matches!(
            client.block_on(import(handle.clone(), path)).unwrap(),
            Err(Failure::Read)
        ));
        client
            .block_on(keep_original(&handle, background))
            .unwrap()
            .unwrap();
        let pictures = client.block_on(load(handle)).unwrap().unwrap();
        assert_eq!(pictures.len(), 3);
        assert_eq!(pictures[2].choice, original.choice);
        assert!(pictures.iter().all(|picture| picture.pixels.is_some()));
    }
}
