//! Device-local camera processing preference. The media adapter chooses the actual
//! level in automatic mode and reports it separately through the capture status.

use crate::{ClientError, ClientHandle, StorageError};

pub(super) const KEY: &str = "camera.quality.v1";

/// Requested camera effect quality, independent of the selected background.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum CameraEffectQuality {
    /// Adjust quality to measured processing headroom.
    Auto,
    /// Prefer a smaller model and reduced inference frequency.
    Light,
    /// Use the larger model for every source frame.
    Full,
}

impl Default for CameraEffectQuality {
    fn default() -> Self {
        if cfg!(any(target_os = "android", target_os = "ios")) {
            Self::Light
        } else {
            Self::Auto
        }
    }
}

impl CameraEffectQuality {
    pub(super) fn restore(bytes: Option<&[u8]>) -> Self {
        match bytes {
            Some([0]) => Self::Auto,
            Some([1]) => Self::Light,
            Some([2]) => Self::Full,
            _ => Self::default(),
        }
    }

    fn encode(self) -> u8 {
        match self {
            Self::Auto => 0,
            Self::Light => 1,
            Self::Full => 2,
        }
    }
}

impl ClientHandle {
    /// Updates the live quality policy and saves it locally, including when effects are off.
    /// # Errors
    /// Closed client, unavailable effects, supersession or storage failure.
    pub async fn set_camera_effect_quality(
        &self,
        quality: CameraEffectQuality,
    ) -> Result<(), ClientError> {
        if self.is_closed() {
            return Err(ClientError::Closed);
        }
        let effects = self.effects().ok_or(ClientError::Configuration)?;
        effects.state.send_if_modified(|state| {
            if state.quality == quality {
                return false;
            }
            state.quality = quality;
            state.revision += 1;
            state.reset();
            true
        });
        let registry = self.inner.registry.clone();
        self.dispatch(async move {
            let saved = registry
                .writer
                .write(move |tx| -> Result<bool, StorageError> {
                    if effects.state.borrow().quality != quality {
                        return Ok(false);
                    }
                    tx.execute(
                        "INSERT OR REPLACE INTO settings(key,value) VALUES(?1,?2)",
                        rusqlite::params![KEY, [quality.encode()].as_slice()],
                    )?;
                    Ok(true)
                })
                .await?;
            if saved {
                Ok(())
            } else {
                Err(ClientError::Superseded)
            }
        })
        .await
    }
}

#[cfg(test)]
mod tests {
    use super::CameraEffectQuality as Quality;

    #[test]
    fn missing_or_corrupt_preferences_use_the_platform_default() {
        let default = if cfg!(any(target_os = "android", target_os = "ios")) {
            Quality::Light
        } else {
            Quality::Auto
        };
        for bytes in [None, Some(&[99][..]), Some(&[2, 1][..])] {
            assert_eq!(Quality::restore(bytes), default);
        }
        for value in [Quality::Light, Quality::Auto, Quality::Full] {
            assert_eq!(Quality::restore(Some(&[value.encode()])), value);
        }
    }
}
