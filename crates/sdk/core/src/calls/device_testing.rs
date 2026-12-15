//! The Voice and video settings' device tests (Test microphone, Play a test sound, Test camera)
//! and what the host's microphone processing runs, as the host's media engine offers them. The
//! engine runs the tests on its own devices and knows its calls; this module owns their contract
//! and hands a client what its engine gave. A host without an engine, or one that can't test,
//! offers none, and a client leaves the rows out.

use super::{
    media_port::{CameraFailure, VideoDestination},
    processing::AudioProcessing,
};
use crate::ClientHandle;
use std::{any::Any, sync::Arc};

/// What the host's microphone processing runs. A client leaves out the settings that would do
/// nothing.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct AudioSupport {
    /// Echo cancellation and noise suppression run on what the microphone sends.
    pub processing: bool,
    /// A speech detector decides what voice activity sends. Without one, automatic sensitivity
    /// sends everything, and only a sensitivity set by hand holds sound back.
    pub speech_detection: bool,
}

/// What Test microphone measures with: the call settings the person chose.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct MicrophoneTestSettings {
    /// The input volume, 0–200 %.
    pub input_volume_percent: u16,
    /// Noise suppression applies; echo cancellation is left out of a test, with no call sound
    /// to cancel.
    pub processing: AudioProcessing,
}

/// Why a Test camera ended by itself.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum CameraTestEnd {
    /// The camera couldn't open, or stopped.
    Failed(CameraFailure),
    /// A call opened its camera: the test let it go.
    CallTookIt,
}

/// A running Test microphone. Dropping it stops the test and lets the microphone go, without
/// waiting.
pub trait MicrophoneTestRun: Send + Sync + 'static {
    /// Follows a new input volume (0–200 %) at once.
    fn set_input_volume(&self, percent: u16);
}

/// A running test sound or Test camera: dropping it stops it and lets the device go, without
/// waiting.
pub type DeviceTestRun = Box<dyn Any + Send + Sync>;

/// The host's device tests, on the devices its calls use. Every test runs on the engine's own
/// threads; the callbacks are called there.
pub trait DeviceTestPort: Send + Sync + 'static {
    /// Starts Test microphone: `level_dbov` hears the level of what the microphone sends, in
    /// dBov (none while nothing is measured), about every 50 ms until the test is dropped.
    /// During a call it shows what the call's open microphone sends.
    fn test_microphone(
        &self,
        settings: MicrophoneTestSettings,
        level_dbov: Box<dyn Fn(Option<i8>) + Send>,
    ) -> Box<dyn MicrophoneTestRun>;

    /// Plays the test sound once at `output_volume_percent` (0–200): through an open call, else
    /// on the speaker calls use. `finished` is called when it ends by itself, never when it is
    /// dropped. `None` when this host can't play it.
    fn play_test_sound(
        &self,
        output_volume_percent: u16,
        finished: Box<dyn FnOnce() + Send>,
    ) -> Option<DeviceTestRun>;

    /// Starts Test camera outside a call: the camera shown in `destination` until the test is
    /// dropped, which revokes it. `ended` is called if the test ends by itself. During a call,
    /// a client shows the call's own preview instead (`CallHandle::bind_local_preview`).
    fn test_camera(
        &self,
        destination: Arc<dyn VideoDestination>,
        ended: Box<dyn FnOnce(CameraTestEnd) + Send>,
    ) -> DeviceTestRun;
}

impl ClientHandle {
    /// What this host's microphone processing runs; nothing without a media engine.
    #[must_use]
    pub fn audio_support(&self) -> AudioSupport {
        self.inner
            .config
            .media_engine
            .as_ref()
            .map_or_else(AudioSupport::default, |engine| engine.audio_support())
    }

    /// The host's device tests, when its media engine offers them.
    #[must_use]
    pub fn device_tests(&self) -> Option<Arc<dyn DeviceTestPort>> {
        self.inner.config.media_engine.as_ref()?.device_tests()
    }
}
