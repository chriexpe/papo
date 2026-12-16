//! Profile-local camera preferences and capture lifetime. The media adapter owns pixels and
//! reports readiness only for the capture and settings it actually processed.

mod quality;
pub use quality::CameraEffectQuality;

use crate::{ClientError, ClientHandle, StorageError};
use rusqlite::OptionalExtension;
use std::sync::Arc;
use tokio::sync::watch;

/// Maximum compressed size of a local replacement image.
pub const MAX_CAMERA_IMAGE_BYTES: usize = 8 * 1024 * 1024;
const BLUR_KEY: &str = "camera.blur.v1";
const KEY: &str = "camera.background.v1";

/// A local camera choice. Custom bytes never enter call signalling or account settings.
#[derive(Clone, Default)]
#[non_exhaustive]
pub enum CameraBackground {
    /// Pass the original picture.
    #[default]
    Off,
    /// Blur strength from 0 (sharp) to 100 (strong). Off skips processing entirely.
    Blur(u8),
    /// Bundled landscape.
    Hills,
    /// Bundled abstract background.
    Dusk,
    /// Encoded local image. Empty or undecodable data blocks the picture.
    Custom(Arc<[u8]>),
}

/// Current state of the camera effect. A failed effect suppresses frames until recovery.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[non_exhaustive]
pub enum CameraEffectStatus {
    /// No active capture, or the effect is off.
    #[default]
    Idle,
    /// Waiting for the first processed picture.
    Loading,
    /// Full quality.
    Full,
    /// Reduced processing cadence.
    Light,
    /// Invalid replacement image.
    InvalidImage,
    /// Model, inference or frame processing failed.
    Failed,
}

/// Coalesced state. A clone shares the image, never the live camera frame.
#[derive(Clone, Default)]
pub struct CameraEffectState {
    /// Selected effect, including while the device is closed.
    pub background: CameraBackground,
    /// Requested processing policy, retained when the effect is off.
    pub quality: CameraEffectQuality,
    /// Status of the current capture only.
    pub status: CameraEffectStatus,
    /// Last selected blur strength, retained across changes of mode.
    pub last_blur: Option<u8>,
    revision: u64,
    // A quality change invalidates pictures without superseding a pending background write.
    background_revision: u64,
    capture: u64,
    owner: Option<Owner>,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Owner {
    Call,
    Preview,
}

impl CameraEffectState {
    /// Changes on every selection, including a retry of the same effect.
    #[must_use]
    pub fn revision(&self) -> u64 {
        self.revision
    }

    fn reset(&mut self) {
        self.status = if self.owner.is_some() && !matches!(self.background, CameraBackground::Off) {
            CameraEffectStatus::Loading
        } else {
            CameraEffectStatus::Idle
        };
    }
}

/// Shared by one client's media factory, its calls and its standalone preview.
#[derive(Clone, Default)]
pub struct CameraEffects {
    state: watch::Sender<CameraEffectState>,
}

impl CameraEffects {
    /// Observes changes without retaining a queue of old pictures.
    #[must_use]
    pub fn subscribe(&self) -> watch::Receiver<CameraEffectState> {
        self.state.subscribe()
    }

    fn select(&self, background: CameraBackground) -> u64 {
        let mut revision = 0;
        self.state.send_modify(|state| {
            state.revision += 1;
            revision = state.revision;
            state.background_revision = revision;
            if let CameraBackground::Blur(strength) = background {
                state.last_blur = Some(strength);
            }
            state.background = background;
            state.reset();
        });
        revision
    }

    /// Reserves a new capture before opening the device. Supersedes any previous owner.
    #[must_use]
    pub fn open(&self) -> CameraEffectCapture {
        let mut id = 0;
        self.state.send_modify(|state| {
            id = state.reserve(Owner::Call);
        });
        CameraEffectCapture {
            id,
            effects: self.clone(),
        }
    }

    /// A standalone preview can replace another preview but never a call that has taken over.
    #[must_use]
    pub fn open_preview(&self) -> Option<CameraEffectCapture> {
        let mut id = None;
        self.state.send_if_modified(|state| {
            if state.owner == Some(Owner::Call) {
                return false;
            }
            id = Some(state.reserve(Owner::Preview));
            true
        });
        id.map(|id| CameraEffectCapture {
            id,
            effects: self.clone(),
        })
    }
}

impl CameraEffectState {
    fn reserve(&mut self, owner: Owner) -> u64 {
        self.capture += 1;
        self.owner = Some(owner);
        self.reset();
        self.capture
    }
}

/// Media adapter's lease. Closing a retired capture cannot clear a newer one's state.
pub struct CameraEffectCapture {
    id: u64,
    effects: CameraEffects,
}

impl CameraEffectCapture {
    /// Snapshot for the next frame. A retired capture must stop delivery.
    #[must_use]
    pub fn current(&self) -> Option<CameraEffectState> {
        let state = self.effects.state.borrow();
        (state.capture == self.id).then(|| state.clone())
    }

    /// Whether a processed frame still belongs to the current selection and device.
    #[must_use]
    pub fn accepts(&self, revision: u64) -> bool {
        let state = self.effects.state.borrow();
        state.capture == self.id && state.revision == revision
    }

    /// Publishes a readiness change only if it still belongs to this capture.
    pub fn report(&self, revision: u64, status: CameraEffectStatus) {
        self.effects.state.send_if_modified(|state| {
            if state.capture != self.id || state.revision != revision || state.status == status {
                return false;
            }
            state.status = status;
            true
        });
    }
}

impl Drop for CameraEffectCapture {
    fn drop(&mut self) {
        self.effects.state.send_if_modified(|state| {
            if state.capture != self.id {
                return false;
            }
            state.owner = None;
            state.reset();
            true
        });
    }
}

impl ClientHandle {
    fn effects(&self) -> Option<CameraEffects> {
        self.inner.config.media_engine.as_ref()?.camera_effects()
    }

    /// Returns no stream when the host has no background processing.
    #[must_use]
    pub fn camera_effects(&self) -> Option<watch::Receiver<CameraEffectState>> {
        self.effects().map(|effects| effects.subscribe())
    }

    pub(crate) async fn restore_camera_background(&self) -> Result<(), ClientError> {
        let Some(effects) = self.effects() else {
            return Ok(());
        };
        let registry = &self.inner.registry;
        let (saved, blur, quality) = registry
            .readers
            .query(registry.path.clone(), |db| {
                let saved: Option<Vec<u8>> = db
                    .query_row(
                        "SELECT substr(value,1,?2) FROM settings WHERE key=?1",
                        rusqlite::params![
                            KEY,
                            i64::try_from(MAX_CAMERA_IMAGE_BYTES + 2).unwrap_or(i64::MAX)
                        ],
                        |row| row.get(0),
                    )
                    .optional()?;
                let blur: Option<Vec<u8>> = db
                    .query_row(
                        "SELECT value FROM settings WHERE key=?1 AND length(value)=1",
                        [BLUR_KEY],
                        |row| row.get(0),
                    )
                    .optional()?;
                let quality: Option<Vec<u8>> = db
                    .query_row(
                        "SELECT value FROM settings WHERE key=?1 AND length(value)=1",
                        [quality::KEY],
                        |row| row.get(0),
                    )
                    .optional()?;
                Ok((saved, blur, quality))
            })
            .await
            .map_err(StorageError::from)?;
        effects.state.send_modify(|state| {
            state.quality = CameraEffectQuality::restore(quality.as_deref());
            if let Some([strength @ 0..=100]) = blur.as_deref() {
                state.last_blur = Some(*strength);
            }
        });
        effects.select(decode(saved.as_deref()));
        Ok(())
    }

    /// Changes the live capture before waiting for storage. Returns after a FULL commit.
    /// # Errors
    /// Closed client, unavailable effects, invalid size or intensity, supersession or storage failure.
    pub async fn set_camera_background(
        &self,
        background: CameraBackground,
    ) -> Result<(), ClientError> {
        if self.is_closed() {
            return Err(ClientError::Closed);
        }
        let effects = self.effects().ok_or(ClientError::Configuration)?;
        if matches!(&background, CameraBackground::Blur(101..))
            || matches!(&background, CameraBackground::Custom(bytes) if bytes.len() > MAX_CAMERA_IMAGE_BYTES)
        {
            return Err(ClientError::Configuration);
        }
        let revision = effects.select(background.clone());
        let registry = self.inner.registry.clone();
        self.dispatch(async move {
            let saved = registry
                .writer
                .write(move |tx| -> Result<bool, StorageError> {
                    if effects.state.borrow().background_revision != revision {
                        return Ok(false);
                    }
                    if let CameraBackground::Blur(strength) = background {
                        tx.execute(
                            "INSERT OR REPLACE INTO settings(key,value) VALUES(?1,?2)",
                            rusqlite::params![BLUR_KEY, [strength].as_slice()],
                        )?;
                    }
                    if let CameraBackground::Off = background {
                        tx.execute("DELETE FROM settings WHERE key=?1", [KEY])?;
                    } else {
                        let bytes = encode(&background);
                        tx.execute(
                            "INSERT OR REPLACE INTO settings(key,value) VALUES(?1,?2)",
                            rusqlite::params![KEY, bytes],
                        )?;
                    }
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

fn encode(background: &CameraBackground) -> Vec<u8> {
    match background {
        CameraBackground::Off => Vec::new(),
        CameraBackground::Blur(percent) => vec![1, *percent],
        CameraBackground::Hills => vec![2],
        CameraBackground::Dusk => vec![3],
        CameraBackground::Custom(bytes) => {
            let mut encoded = Vec::with_capacity(bytes.len() + 1);
            encoded.push(4);
            encoded.extend_from_slice(bytes);
            encoded
        }
    }
}

fn decode(bytes: Option<&[u8]>) -> CameraBackground {
    match bytes {
        None => CameraBackground::Off,
        Some([1, percent @ 0..=100]) => CameraBackground::Blur(*percent),
        Some([2]) => CameraBackground::Hills,
        Some([3]) => CameraBackground::Dusk,
        Some([4, image @ ..]) if image.len() <= MAX_CAMERA_IMAGE_BYTES => {
            CameraBackground::Custom(image.into())
        }
        // Corrupt saved data must never silently select the raw camera.
        Some(_) => CameraBackground::Custom(Arc::default()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn retired_devices_and_settings_cannot_report_or_publish() {
        let effects = CameraEffects::default();
        let old = effects.open_preview().unwrap();
        let revision = effects.select(CameraBackground::Hills);
        let current = effects.open();
        assert!(effects.open_preview().is_none());
        assert!(!old.accepts(revision));
        old.report(revision, CameraEffectStatus::Full);
        drop(old);
        assert_eq!(
            current.current().unwrap().status,
            CameraEffectStatus::Loading
        );
        let retry = effects.select(CameraBackground::Dusk);
        assert!(!current.accepts(revision));
        current.report(retry, CameraEffectStatus::Light);
        current.report(revision, CameraEffectStatus::Failed);
        assert_eq!(current.current().unwrap().status, CameraEffectStatus::Light);
        drop(current);
        assert_eq!(
            effects.subscribe().borrow().status,
            CameraEffectStatus::Idle
        );
    }

    #[test]
    fn only_absence_means_off() {
        assert!(matches!(decode(None), CameraBackground::Off));
        for value in [&[][..], &[1, 101], &[4], &[99]] {
            assert!(
                matches!(decode(Some(value)), CameraBackground::Custom(bytes) if bytes.is_empty())
            );
        }
        let image = CameraBackground::Custom(Arc::from([8, 9]));
        assert!(
            matches!(decode(Some(&encode(&image))), CameraBackground::Custom(bytes) if *bytes == [8,9])
        );
    }
}
