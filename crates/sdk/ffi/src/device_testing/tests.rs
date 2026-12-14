//! Device tests through the FFI, with the engine's part played by hand.

use super::*;
use sdk::{FakeVideoDestination, VideoDestinationId};

type Level = Box<dyn Fn(Option<i8>) + Send>;
type Ended = Box<dyn FnOnce(sdk::CameraTestEnd) + Send>;

/// Keeps what each test was handed, so a test can play the engine's part.
#[derive(Default)]
struct Engine {
    level: Mutex<Option<Level>>,
    finished: Mutex<Option<Box<dyn FnOnce() + Send>>>,
    ended: Mutex<Option<Ended>>,
    volume: Arc<Mutex<Option<u16>>>,
    sound_missing: bool,
}

struct Run(Arc<Mutex<Option<u16>>>);
impl sdk::MicrophoneTestRun for Run {
    fn set_input_volume(&self, percent: u16) {
        *self.0.lock().unwrap() = Some(percent);
    }
}

impl sdk::DeviceTestPort for Engine {
    fn test_microphone(
        &self,
        _: sdk::MicrophoneTestSettings,
        level_dbov: Level,
    ) -> Box<dyn sdk::MicrophoneTestRun> {
        *self.level.lock().unwrap() = Some(level_dbov);
        Box::new(Run(Arc::clone(&self.volume)))
    }

    fn play_test_sound(
        &self,
        _: u16,
        finished: Box<dyn FnOnce() + Send>,
    ) -> Option<sdk::DeviceTestRun> {
        if self.sound_missing {
            return None;
        }
        *self.finished.lock().unwrap() = Some(finished);
        Some(Box::new(()))
    }

    fn test_camera(&self, _: Arc<dyn sdk::VideoDestination>, ended: Ended) -> sdk::DeviceTestRun {
        *self.ended.lock().unwrap() = Some(ended);
        Box::new(())
    }
}

fn tests(engine: &Arc<Engine>) -> FfiDeviceTests {
    FfiDeviceTests {
        port: Arc::clone(engine) as Arc<dyn sdk::DeviceTestPort>,
    }
}

fn preview() -> Arc<FfiVideoDestination> {
    let native = Arc::new(FakeVideoDestination::new(VideoDestinationId::from_raw(7)));
    FfiVideoDestination::for_preview(native, watch::channel(false).1)
}

#[tokio::test]
async fn the_meter_reads_the_latest_level_and_follows_the_volume() {
    let engine = Arc::new(Engine::default());
    let test = tests(&engine).test_microphone(100, true, FfiNoiseSuppressionLevel::Low);
    assert_eq!(test.next().await.unwrap().unwrap().level_dbov, None);
    let level = engine.level.lock().unwrap().take().unwrap();
    level(Some(-40));
    level(Some(-12));
    assert_eq!(test.next().await.unwrap().unwrap().level_dbov, Some(-12));
    test.set_input_volume(150);
    assert_eq!(*engine.volume.lock().unwrap(), Some(150));
}

#[tokio::test]
async fn the_meter_ends_once_the_test_stops() {
    let engine = Arc::new(Engine::default());
    let test = tests(&engine).test_microphone(100, false, FfiNoiseSuppressionLevel::Low);
    test.stop();
    assert!(test.next().await.unwrap().is_none());
    test.set_input_volume(50);
    assert_eq!(*engine.volume.lock().unwrap(), None);
}

#[tokio::test]
async fn a_test_sound_says_when_it_played_out() {
    let engine = Arc::new(Engine::default());
    let sound = tests(&engine).play_test_sound(100).unwrap();
    engine.finished.lock().unwrap().take().unwrap()();
    assert!(sound.wait_finished().await.is_ok());
}

#[test]
fn a_host_without_a_test_sound_says_unavailable() {
    let engine = Arc::new(Engine {
        sound_missing: true,
        ..Engine::default()
    });
    assert!(matches!(
        tests(&engine).play_test_sound(100),
        Err(FfiError::Unavailable)
    ));
}

#[tokio::test]
async fn a_camera_test_says_why_it_ended_and_nothing_when_stopped() {
    let engine = Arc::new(Engine::default());
    let busy = tests(&engine).test_camera(&preview()).unwrap();
    let ended = engine.ended.lock().unwrap().take().unwrap();
    ended(sdk::CameraTestEnd::Failed(sdk::CameraFailure::Busy));
    assert_eq!(busy.wait_ended().await, Some(FfiCameraTestEnd::Busy));

    let stopped = tests(&engine).test_camera(&preview()).unwrap();
    drop(engine.ended.lock().unwrap().take());
    stopped.stop();
    assert_eq!(stopped.wait_ended().await, None);
}

#[test]
fn a_released_preview_starts_no_camera_test() {
    let engine = Arc::new(Engine::default());
    let destination = preview();
    destination.release();
    assert!(matches!(
        tests(&engine).test_camera(&destination),
        Err(FfiError::Closed)
    ));
}
