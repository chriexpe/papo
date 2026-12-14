//! Translates the SDK's device-local background choice and readiness. Never exports image bytes.

use crate::{client::FfiClient, error::FfiError, subscription::Watch};
use papo_sdk_ui::sdk::{
    CameraBackground, CameraEffectQuality, CameraEffectState, CameraEffectStatus,
};
use std::sync::{Arc, Mutex, PoisonError};

/// Local background choice. Only a custom selection needs encoded image bytes.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiCameraBackground {
    /// Original camera.
    Off,
    /// Adjusted by the supplied strength.
    Blur,
    /// Bundled landscape.
    Hills,
    /// Bundled gradient.
    Dusk,
    /// User-selected image.
    Custom,
}

/// Saved processing policy. The status reports the actual level separately.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiCameraEffectQuality {
    /// Adapt to measured processing headroom.
    Auto,
    /// Lower processing cost.
    Light,
    /// Larger model on every source frame.
    Full,
}

/// Status of the current capture.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiCameraEffectStatus {
    /// No processing requested or no open camera.
    Idle,
    /// Waiting for processed frames.
    Loading,
    /// Full processing quality.
    Full,
    /// Reduced processing cadence.
    Light,
    /// Replacement could not be read.
    InvalidImage,
    /// No processed video available.
    Failed,
}

/// No local image payload is echoed to observers.
#[derive(uniffi::Record)]
pub struct FfiCameraEffectState {
    /// Current selection.
    pub background: FfiCameraBackground,
    /// Strength in percent for blur.
    pub strength: u8,
    /// Requested quality, including while the camera is closed.
    pub quality: FfiCameraEffectQuality,
    /// Readiness of the camera.
    pub status: FfiCameraEffectStatus,
    /// The blur strength last chosen, kept while another background is on.
    pub last_blur: Option<u8>,
    /// Which saved image is the background (`FfiClient::saved_camera_images`' identity).
    pub image: Option<String>,
}

impl FfiCameraEffectState {
    /// `value` with `image`, the current saved image's identity, worked out by the caller.
    fn of(value: &CameraEffectState, image: Option<String>) -> Self {
        let (background, strength) = match &value.background {
            CameraBackground::Off => (FfiCameraBackground::Off, 0),
            CameraBackground::Blur(percent) => (FfiCameraBackground::Blur, *percent),
            CameraBackground::Hills => (FfiCameraBackground::Hills, 0),
            CameraBackground::Dusk => (FfiCameraBackground::Dusk, 0),
            _ => (FfiCameraBackground::Custom, 0),
        };
        let status = match value.status {
            CameraEffectStatus::Idle => FfiCameraEffectStatus::Idle,
            CameraEffectStatus::Loading => FfiCameraEffectStatus::Loading,
            CameraEffectStatus::Full => FfiCameraEffectStatus::Full,
            CameraEffectStatus::Light => FfiCameraEffectStatus::Light,
            CameraEffectStatus::InvalidImage => FfiCameraEffectStatus::InvalidImage,
            _ => FfiCameraEffectStatus::Failed,
        };
        Self {
            background,
            strength,
            quality: match value.quality {
                CameraEffectQuality::Full => FfiCameraEffectQuality::Full,
                CameraEffectQuality::Light => FfiCameraEffectQuality::Light,
                _ => FfiCameraEffectQuality::Auto,
            },
            status,
            last_blur: value.last_blur,
            image,
        }
    }
}

/// Initial selection followed by coalesced changes.
#[derive(uniffi::Object)]
pub struct FfiCameraEffects {
    stream: Watch<CameraEffectState>,
    // The current saved image's identity by background revision: hashing an image is done once
    // per image, by its shared bytes, not on each status or quality change.
    image: Mutex<Option<(ImageKey, Option<String>)>>,
    handle: papo_sdk_ui::sdk::ClientHandle,
}

/// One chosen background's bytes, by where they are shared and their length.
type ImageKey = (usize, usize);

fn image_key(background: &CameraBackground) -> ImageKey {
    match background {
        CameraBackground::Custom(bytes) => (bytes.as_ptr() as usize, bytes.len()),
        _ => (0, 0),
    }
}

#[uniffi::export]
impl FfiCameraEffects {
    /// Returns no value after cancellation.
    /// # Errors
    /// Returns busy for a concurrent pull.
    pub async fn next(&self) -> Result<Option<FfiCameraEffectState>, FfiError> {
        let Some(state) = self.stream.next().await? else {
            return Ok(None);
        };
        let key = image_key(&state.background);
        let known = self
            .image
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .as_ref()
            .filter(|(seen, _)| *seen == key)
            .map(|(_, image)| image.clone());
        let image = if let Some(image) = known {
            image
        } else {
            let id = self
                .handle
                .chosen_camera_image(state.background.clone())
                .await?;
            let image = id.map(|id| id.to_string());
            *self.image.lock().unwrap_or_else(PoisonError::into_inner) = Some((key, image.clone()));
            image
        };
        Ok(Some(FfiCameraEffectState::of(&state, image)))
    }

    /// Ends only this observation.
    pub fn cancel(&self) {
        self.stream.close();
    }
}

#[uniffi::export]
impl FfiClient {
    /// Absent when the native host has no background processor.
    #[must_use]
    pub fn camera_effects(&self) -> Option<Arc<FfiCameraEffects>> {
        let stream = Watch::new(self.handle.camera_effects()?);
        Some(Arc::new(FfiCameraEffects {
            stream,
            image: Mutex::new(None),
            handle: self.handle.clone(),
        }))
    }

    /// Updates processing quality without changing the selected effect.
    /// # Errors
    /// Reports a closed host, unavailable effects, supersession or storage failure.
    pub async fn set_camera_effect_quality(
        &self,
        quality: FfiCameraEffectQuality,
    ) -> Result<(), FfiError> {
        let policy = match quality {
            FfiCameraEffectQuality::Auto => CameraEffectQuality::Auto,
            FfiCameraEffectQuality::Light => CameraEffectQuality::Light,
            FfiCameraEffectQuality::Full => CameraEffectQuality::Full,
        };
        self.handle.set_camera_effect_quality(policy).await?;
        Ok(())
    }

    /// Sets the profile's selection, including while a camera is open.
    /// # Errors
    /// Reports invalid options, a closed host or storage failure.
    pub async fn set_camera_background(
        &self,
        mode: FfiCameraBackground,
        strength: u8,
        image: Vec<u8>,
    ) -> Result<(), FfiError> {
        let background = match mode {
            FfiCameraBackground::Off => CameraBackground::Off,
            FfiCameraBackground::Blur => CameraBackground::Blur(strength),
            FfiCameraBackground::Hills => CameraBackground::Hills,
            FfiCameraBackground::Dusk => CameraBackground::Dusk,
            FfiCameraBackground::Custom => CameraBackground::Custom(image.into()),
        };
        self.handle.set_camera_background(background).await?;
        Ok(())
    }
}
