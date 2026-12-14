//! The Voice and video settings' device tests (Test microphone, Play a test sound, Test camera)
//! and what the host's microphone processing runs, for a host that reaches the engine only
//! through the SDK. The engine runs the tests; these objects hold them, and stopping one (or
//! dropping it) lets the device go.

use crate::{
    call_native::FfiVideoDestination, call_settings::FfiNoiseSuppressionLevel, client::FfiClient,
    error::FfiError, subscription::Watch,
};
use papo_sdk_ui::sdk;
use std::sync::{Arc, Mutex, PoisonError};
use tokio::sync::watch;

/// What the host's microphone processing runs. A client leaves out the settings that would do
/// nothing.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Record)]
pub struct FfiAudioSupport {
    /// Echo cancellation and noise suppression run.
    pub processing: bool,
    /// A speech detector decides what voice activity sends; without one, automatic sensitivity
    /// sends everything.
    pub speech_detection: bool,
}

impl From<sdk::AudioSupport> for FfiAudioSupport {
    fn from(value: sdk::AudioSupport) -> Self {
        Self {
            processing: value.processing,
            speech_detection: value.speech_detection,
        }
    }
}

/// Why a Test camera ended by itself.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCameraTestEnd {
    /// There is no camera, or it couldn't open or stopped.
    Unavailable,
    /// Another app holds the camera.
    Busy,
    /// A call opened the camera: the test let it go.
    CallTookIt,
}

impl From<sdk::CameraTestEnd> for FfiCameraTestEnd {
    fn from(value: sdk::CameraTestEnd) -> Self {
        match value {
            sdk::CameraTestEnd::Failed(sdk::CameraFailure::Busy) => Self::Busy,
            sdk::CameraTestEnd::CallTookIt => Self::CallTookIt,
            _ => Self::Unavailable,
        }
    }
}

/// One reading of Test microphone's meter.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Record)]
pub struct FfiMicrophoneLevel {
    /// What the microphone sends, in dBov (-127 through 0); none while nothing is measured.
    pub level_dbov: Option<i8>,
}

/// The host's device tests.
#[derive(uniffi::Object)]
pub struct FfiDeviceTests {
    port: Arc<dyn sdk::DeviceTestPort>,
}

#[uniffi::export]
impl FfiDeviceTests {
    /// Starts Test microphone with the call settings the person chose: the input volume
    /// (0–200 %) and noise suppression. The microphone stays open until the test stops.
    #[must_use]
    pub fn test_microphone(
        &self,
        input_volume_percent: u16,
        noise_suppression: bool,
        noise_suppression_level: FfiNoiseSuppressionLevel,
    ) -> Arc<FfiMicrophoneTest> {
        let settings = sdk::MicrophoneTestSettings {
            input_volume_percent,
            processing: sdk::AudioProcessing {
                echo_cancellation: false,
                noise_suppression,
                noise_suppression_level: noise_suppression_level.into(),
            },
        };
        let (levels, heard) = watch::channel(None);
        let run = self.port.test_microphone(
            settings,
            Box::new(move |level| {
                levels.send_replace(level);
            }),
        );
        Arc::new(FfiMicrophoneTest {
            run: Mutex::new(Some(run)),
            levels: Watch::new(heard),
        })
    }

    /// Plays the test sound once at `output_volume_percent` (0–200).
    ///
    /// # Errors
    /// Unavailable when this host can't play it.
    pub fn play_test_sound(
        &self,
        output_volume_percent: u16,
    ) -> Result<Arc<FfiTestSound>, FfiError> {
        let (done, finished) = watch::channel(false);
        let run = self
            .port
            .play_test_sound(
                output_volume_percent,
                Box::new(move || {
                    done.send_replace(true);
                }),
            )
            .ok_or(FfiError::Unavailable)?;
        Ok(Arc::new(FfiTestSound {
            run: Mutex::new(Some(run)),
            finished,
        }))
    }

    /// Starts Test camera outside a call, shown in `destination` (one made for a preview) until
    /// the test stops, which revokes it. During a call, bind the call's own preview instead.
    ///
    /// # Errors
    /// Closed when the destination was already released.
    pub fn test_camera(
        &self,
        destination: &Arc<FfiVideoDestination>,
    ) -> Result<Arc<FfiCameraTest>, FfiError> {
        let destination = destination.unbound()?;
        let (end, ended) = watch::channel(None);
        let run = self.port.test_camera(
            destination,
            Box::new(move |why| {
                end.send_replace(Some(FfiCameraTestEnd::from(why)));
            }),
        );
        Ok(Arc::new(FfiCameraTest {
            run: Mutex::new(Some(run)),
            ended,
        }))
    }
}

/// A running Test microphone.
#[derive(uniffi::Object)]
pub struct FfiMicrophoneTest {
    run: Mutex<Option<Box<dyn sdk::MicrophoneTestRun>>>,
    levels: Watch<Option<i8>>,
}

#[uniffi::export]
impl FfiMicrophoneTest {
    /// The meter's current level, then each change. Returns no value once the test stops.
    ///
    /// # Errors
    /// Busy for a concurrent pull.
    pub async fn next(&self) -> Result<Option<FfiMicrophoneLevel>, FfiError> {
        let level = self.levels.next().await?;
        Ok(level.map(|level_dbov| FfiMicrophoneLevel { level_dbov }))
    }

    /// Follows a new input volume (0–200 %) at once.
    pub fn set_input_volume(&self, percent: u16) {
        if let Some(run) = self
            .run
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .as_ref()
        {
            run.set_input_volume(percent);
        }
    }

    /// Stops the test and lets the microphone go.
    pub fn stop(&self) {
        let run = self
            .run
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .take();
        drop(run);
        self.levels.close();
    }
}

/// The test sound while it plays.
#[derive(uniffi::Object)]
pub struct FfiTestSound {
    run: Mutex<Option<sdk::DeviceTestRun>>,
    finished: watch::Receiver<bool>,
}

#[uniffi::export]
impl FfiTestSound {
    /// Waits until the sound ends by itself: played out, refused or failed.
    ///
    /// # Errors
    /// Cancelled when it was stopped first.
    pub async fn wait_finished(&self) -> Result<(), FfiError> {
        let mut finished = self.finished.clone();
        finished
            .wait_for(|done| *done)
            .await
            .map(|_| ())
            .map_err(|_| FfiError::Cancelled)
    }

    /// Stops the sound.
    pub fn stop(&self) {
        let run = self
            .run
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .take();
        drop(run);
    }
}

/// A running Test camera.
#[derive(uniffi::Object)]
pub struct FfiCameraTest {
    run: Mutex<Option<sdk::DeviceTestRun>>,
    ended: watch::Receiver<Option<FfiCameraTestEnd>>,
}

#[uniffi::export]
impl FfiCameraTest {
    /// Waits until the test ends by itself, and says why; none when it was stopped first.
    pub async fn wait_ended(&self) -> Option<FfiCameraTestEnd> {
        let mut ended = self.ended.clone();
        ended
            .wait_for(Option::is_some)
            .await
            .ok()
            .and_then(|why| *why)
    }

    /// Stops the test, lets the camera go and revokes its destination.
    pub fn stop(&self) {
        let run = self
            .run
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .take();
        drop(run);
    }
}

#[uniffi::export]
impl FfiClient {
    /// What this host's microphone processing runs.
    #[must_use]
    pub fn audio_support(&self) -> FfiAudioSupport {
        self.handle.audio_support().into()
    }

    /// The host's device tests; absent where its media engine offers none.
    #[must_use]
    pub fn device_tests(&self) -> Option<Arc<FfiDeviceTests>> {
        let port = self.handle.device_tests()?;
        Some(Arc::new(FfiDeviceTests { port }))
    }
}

#[cfg(test)]
mod tests;
