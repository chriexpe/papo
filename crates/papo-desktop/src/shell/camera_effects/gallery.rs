//! The gallery's pictures for the desktop: the SDK decodes each thumbnail (one at a time) and
//! checks and keeps imported images; this turns thumbnails into pixels and reads the file picked.

use super::{Choice, Failure, Picture};
use papo_sdk::{
    CameraBackground, CameraImageId, CameraImport, CameraThumbnail, ClientHandle,
    MAX_CAMERA_IMAGE_BYTES,
};
use rune::Pixels;
use std::{io::Read, path::PathBuf};

fn pixels(thumbnail: CameraThumbnail) -> Pixels {
    let pixels = Pixels::new();
    pixels.set(thumbnail.width_px, thumbnail.height_px, thumbnail.rgba);
    pixels
}

async fn thumbnail(client: &ClientHandle, background: CameraBackground) -> Option<Pixels> {
    client
        .camera_thumbnail(background)
        .await
        .ok()
        .flatten()
        .map(pixels)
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
    match client
        .import_camera_image(bytes)
        .await
        .map_err(|_| Failure::Save)?
    {
        CameraImport::Full => Err(Failure::Full),
        // An unreadable original is left out, as before: it never takes a place.
        CameraImport::Saved { .. } | CameraImport::Unreadable => Ok(()),
    }
}

pub(super) async fn load(client: ClientHandle) -> Result<Vec<Picture>, Failure> {
    let mut pictures = vec![
        Picture {
            choice: Choice::Hills,
            pixels: thumbnail(&client, CameraBackground::Hills).await,
        },
        Picture {
            choice: Choice::Dusk,
            pixels: thumbnail(&client, CameraBackground::Dusk).await,
        },
    ];
    for id in client
        .saved_camera_images()
        .await
        .map_err(|_| Failure::Save)?
    {
        let pixels = client
            .saved_camera_thumbnail(id)
            .await
            .map_err(|_| Failure::Read)?
            .map(pixels);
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
    let bytes = tokio::task::spawn_blocking(move || {
        let file = std::fs::File::open(path).ok()?;
        let mut bytes = Vec::new();
        file.take(MAX_CAMERA_IMAGE_BYTES as u64 + 1)
            .read_to_end(&mut bytes)
            .ok()?;
        Some(bytes)
    })
    .await
    .ok()
    .flatten()
    .ok_or(Failure::Read)?;
    let bytes: std::sync::Arc<[u8]> = bytes.into();
    let imported = client
        .import_camera_image(bytes.clone())
        .await
        .map_err(|_| Failure::Save)?;
    let (id, thumbnail): (CameraImageId, CameraThumbnail) = match imported {
        CameraImport::Saved { id, thumbnail } => (id, thumbnail),
        CameraImport::Unreadable => return Err(Failure::Read),
        CameraImport::Full => return Err(Failure::Full),
    };
    Ok((
        CameraBackground::Custom(bytes),
        Picture {
            choice: Choice::Saved(id),
            pixels: Some(pixels(thumbnail)),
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
            // The engine decodes the pictures, as in the app.
            ClientConfig {
                media_engine: Some(Arc::new(papo_call::GstreamerMediaFactory::default())),
                ..ClientConfig::default()
            },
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
