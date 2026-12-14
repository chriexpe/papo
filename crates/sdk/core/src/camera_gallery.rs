//! The camera background gallery as any client shows it: thumbnails of the bundled pictures and
//! the saved images, importing an image (checked, then saved), choosing a saved one by
//! its identity, and which saved image is the current background. The saved copies are
//! `camera_library`'s, the choice `camera_effects`'; decoding is the media engine's
//! (`MediaEngineFactory::camera_thumbnail`), so a client never decodes an image itself.

use crate::{CameraBackground, CameraImageId, ClientError, ClientHandle, MAX_CAMERA_IMAGE_BYTES};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use std::{fmt, str::FromStr, sync::Arc};

/// A small picture of a background for the gallery, 16 : 9, as RGBA rows.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CameraThumbnail {
    /// Width in pixels.
    pub width_px: u32,
    /// Height in pixels.
    pub height_px: u32,
    /// `width_px × height_px` pixels, four bytes each, top row first.
    pub rgba: Vec<u8>,
}

/// What importing an image came to.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CameraImport {
    /// Saved, or already saved.
    Saved {
        /// The saved image's identity.
        id: CameraImageId,
        /// Its gallery thumbnail.
        thumbnail: CameraThumbnail,
    },
    /// Not a JPEG, PNG or WebP this host can read, or over `MAX_CAMERA_IMAGE_BYTES`.
    Unreadable,
    /// The gallery holds `MAX_SAVED_CAMERA_IMAGES` already: one must go first.
    Full,
}

/// Text form, for a client to keep and hand back: URL-safe base64 of the content hash.
impl fmt::Display for CameraImageId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&URL_SAFE_NO_PAD.encode(self.bytes()))
    }
}

impl FromStr for CameraImageId {
    type Err = ClientError;

    fn from_str(text: &str) -> Result<Self, Self::Err> {
        let bytes: [u8; 32] = URL_SAFE_NO_PAD
            .decode(text)
            .ok()
            .and_then(|bytes| bytes.try_into().ok())
            .ok_or(ClientError::Configuration)?;
        Ok(Self::from_bytes(bytes))
    }
}

impl ClientHandle {
    /// `background`'s thumbnail, decoded off the caller's thread; none where this host can't
    /// decode it (no media engine, or an unreadable image). Off and Blur have none.
    /// # Errors
    /// Returns a closed client or an executor failure.
    pub async fn camera_thumbnail(
        &self,
        background: CameraBackground,
    ) -> Result<Option<CameraThumbnail>, ClientError> {
        if self.is_closed() {
            return Err(ClientError::Closed);
        }
        let Some(engine) = self.inner.config.media_engine.clone() else {
            return Ok(None);
        };
        // On the SDK's runtime: a foreign caller's executor has no blocking pool.
        self.dispatch(async move {
            tokio::task::spawn_blocking(move || engine.camera_thumbnail(&background))
                .await
                .map_err(|_| ClientError::Executor)
        })
        .await
    }

    /// A saved image's thumbnail; none when it is gone or unreadable.
    /// # Errors
    /// Returns a closed client, a storage or an executor failure.
    pub async fn saved_camera_thumbnail(
        &self,
        id: CameraImageId,
    ) -> Result<Option<CameraThumbnail>, ClientError> {
        match self.saved_camera_image(id).await? {
            Some(bytes) => self.camera_thumbnail(CameraBackground::Custom(bytes)).await,
            None => Ok(None),
        }
    }

    /// Checks `bytes` can be shown and saves them in the gallery; choosing them is the client's
    /// (a choice made meanwhile may stand). An unreadable file never takes a place in the gallery.
    /// # Errors
    /// Returns a closed client, a storage or an executor failure.
    pub async fn import_camera_image(&self, bytes: Arc<[u8]>) -> Result<CameraImport, ClientError> {
        if bytes.is_empty() || bytes.len() > MAX_CAMERA_IMAGE_BYTES {
            return Ok(CameraImport::Unreadable);
        }
        let Some(thumbnail) = self
            .camera_thumbnail(CameraBackground::Custom(bytes.clone()))
            .await?
        else {
            return Ok(CameraImport::Unreadable);
        };
        let Some(id) = self.save_camera_image(bytes).await? else {
            return Ok(CameraImport::Full);
        };
        Ok(CameraImport::Saved { id, thumbnail })
    }

    /// Chooses a saved image as the background.
    /// # Errors
    /// Returns `NotFound` when it is no longer saved, or what choosing a background returns.
    pub async fn choose_camera_image(&self, id: CameraImageId) -> Result<(), ClientError> {
        let bytes = self
            .saved_camera_image(id)
            .await?
            .ok_or(ClientError::NotFound)?;
        self.set_camera_background(CameraBackground::Custom(bytes))
            .await
    }
}

impl ClientHandle {
    /// Which saved image `background` is, hashed on the SDK's blocking pool: a foreign caller
    /// may be on its UI thread.
    /// # Errors
    /// Returns a closed client or an executor failure.
    pub async fn chosen_camera_image(
        &self,
        background: CameraBackground,
    ) -> Result<Option<CameraImageId>, ClientError> {
        if !matches!(background, CameraBackground::Custom(_)) {
            return Ok(None);
        }
        self.dispatch(async move {
            tokio::task::spawn_blocking(move || chosen_camera_image(&background))
                .await
                .map_err(|_| ClientError::Executor)
        })
        .await
    }
}

/// Which saved image `background` is, by its content; none for any other background. Hashes up
/// to `MAX_CAMERA_IMAGE_BYTES`: call it off the UI thread, once per change of background.
#[must_use]
pub fn chosen_camera_image(background: &CameraBackground) -> Option<CameraImageId> {
    match background {
        CameraBackground::Custom(bytes) if !bytes.is_empty() => Some(CameraImageId::of(bytes)),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_image_id_reads_back_from_its_text_and_nothing_else_does() {
        let id = CameraImageId::of(b"hills");
        let text = id.to_string();
        assert_eq!(text.parse::<CameraImageId>().unwrap(), id);
        assert!("not-an-id".parse::<CameraImageId>().is_err());
        assert!("".parse::<CameraImageId>().is_err());
    }

    #[test]
    fn only_a_saved_image_has_an_identity() {
        let bytes: Arc<[u8]> = Arc::from(&b"picture"[..]);
        assert_eq!(
            chosen_camera_image(&CameraBackground::Custom(bytes.clone())),
            Some(CameraImageId::of(&bytes))
        );
        assert_eq!(chosen_camera_image(&CameraBackground::Hills), None);
        assert_eq!(chosen_camera_image(&CameraBackground::Blur(40)), None);
    }
}
