//! The camera background gallery for a foreign host: saved images by their text identity,
//! importing one, choosing one, removing one, and thumbnails. Image bytes go in only on import;
//! a saved image is chosen by identity, in Rust.

use crate::{camera_effects::FfiCameraBackground, client::FfiClient, error::FfiError};
use papo_sdk_ui::sdk::{CameraBackground, CameraImageId, CameraImport, CameraThumbnail};

/// A gallery thumbnail, 16 : 9, as RGBA rows.
#[derive(uniffi::Record)]
pub struct FfiCameraThumbnail {
    /// Width in pixels.
    pub width_px: u32,
    /// Height in pixels.
    pub height_px: u32,
    /// `width_px × height_px` pixels, four bytes each (R, G, B, A), top row first.
    pub rgba: Vec<u8>,
}

impl From<CameraThumbnail> for FfiCameraThumbnail {
    fn from(value: CameraThumbnail) -> Self {
        Self {
            width_px: value.width_px,
            height_px: value.height_px,
            rgba: value.rgba,
        }
    }
}

/// What importing an image came to.
#[derive(uniffi::Enum)]
pub enum FfiCameraImport {
    /// Saved, or already saved; `choose_camera_image` makes it the background.
    Saved {
        /// The saved image's identity.
        id: String,
        /// Its gallery thumbnail.
        thumbnail: FfiCameraThumbnail,
    },
    /// Not a JPEG, PNG or WebP this phone can read, or over 8 MiB.
    Unreadable,
    /// The gallery is full: an image must be removed first.
    Full,
}

fn image_id(text: &str) -> Result<CameraImageId, FfiError> {
    text.parse().map_err(|_| FfiError::InvalidInput)
}

#[uniffi::export]
impl FfiClient {
    /// The saved images' identities, oldest first.
    /// # Errors
    /// Reports a closed client or a storage failure.
    pub async fn saved_camera_images(&self) -> Result<Vec<String>, FfiError> {
        let ids = self.handle.saved_camera_images().await?;
        Ok(ids.iter().map(ToString::to_string).collect())
    }

    /// A bundled picture's thumbnail (Hills, Dusk), or a saved image's when `image` names one;
    /// none for Off and Blur, or where it can't be read.
    /// # Errors
    /// Reports a malformed identity, a closed client or a storage failure.
    pub async fn camera_thumbnail(
        &self,
        background: FfiCameraBackground,
        image: Option<String>,
    ) -> Result<Option<FfiCameraThumbnail>, FfiError> {
        let thumbnail = match (background, image) {
            (FfiCameraBackground::Hills, _) => {
                self.handle
                    .camera_thumbnail(CameraBackground::Hills)
                    .await?
            }
            (FfiCameraBackground::Dusk, _) => {
                self.handle.camera_thumbnail(CameraBackground::Dusk).await?
            }
            (FfiCameraBackground::Custom, Some(id)) => {
                self.handle.saved_camera_thumbnail(image_id(&id)?).await?
            }
            _ => None,
        };
        Ok(thumbnail.map(Into::into))
    }

    /// Checks an encoded image and saves it in the gallery.
    /// # Errors
    /// Reports a closed client, unavailable effects or a storage failure.
    pub async fn import_camera_image(&self, bytes: Vec<u8>) -> Result<FfiCameraImport, FfiError> {
        Ok(match self.handle.import_camera_image(bytes.into()).await? {
            CameraImport::Saved { id, thumbnail } => FfiCameraImport::Saved {
                id: id.to_string(),
                thumbnail: thumbnail.into(),
            },
            CameraImport::Unreadable => FfiCameraImport::Unreadable,
            CameraImport::Full => FfiCameraImport::Full,
        })
    }

    /// Chooses a saved image as the background.
    /// # Errors
    /// Reports a malformed or no longer saved identity, or what choosing a background reports.
    pub async fn choose_camera_image(&self, id: String) -> Result<(), FfiError> {
        self.handle.choose_camera_image(image_id(&id)?).await?;
        Ok(())
    }

    /// Removes a saved image from the gallery; the current background keeps its own copy.
    /// # Errors
    /// Reports a malformed identity, a closed client or a storage failure.
    pub async fn remove_camera_image(&self, id: String) -> Result<(), FfiError> {
        self.handle.remove_camera_image(image_id(&id)?).await?;
        Ok(())
    }
}
