//! The iOS host's call devices: Core Audio for the microphone and the speaker, `AVFoundation` for
//! the camera. The audio session, its route and the permissions are Swift's.
use gstreamer::{Element, ElementFactory, State, glib::WeakRef, prelude::*};
use papo_call::{AudioDeviceId, DeviceChoice, MediaDevices};
use papo_sdk::{AudioDeviceKind, CameraFacing};
use std::sync::{
    LazyLock, Mutex, PoisonError,
    atomic::{AtomicU64, Ordering},
};

/// Counts the ways that iOS sent the sound since the app started. To the engine each is a device of
/// its own, so that it opens the microphone and the speaker anew and learns the new room's echo.
static SOUND_WAY: AtomicU64 = AtomicU64::new(0);

/// The speaker that a call opened last.
static SPEAKER: LazyLock<Mutex<WeakRef<Element>>> = LazyLock::new(Mutex::default);

/// The devices `papo_ios_native_services` gives papo-call's one media factory.
pub struct IosDevices;

impl MediaDevices for IosDevices {
    fn microphone(&self) -> Option<Element> {
        audio_device("osxaudiosrc")
    }

    fn speaker(&self) -> Option<Element> {
        let speaker = audio_device("osxaudiosink")?;
        *SPEAKER.lock().unwrap_or_else(PoisonError::into_inner) = speaker.downgrade();
        Some(speaker)
    }

    fn chosen(&self, _kind: AudioDeviceKind) -> DeviceChoice {
        let way = SOUND_WAY.load(Ordering::Acquire);
        DeviceChoice::Listed {
            id: AudioDeviceId::from_stored(way.to_string()),
            listing: way,
            selection: 0,
        }
    }

    fn open_chosen(&self, kind: AudioDeviceKind, _way: &AudioDeviceId) -> Option<Element> {
        match kind {
            AudioDeviceKind::Microphone => self.microphone(),
            AudioDeviceKind::Speaker => self.speaker(),
        }
    }

    fn camera(&self, facing: CameraFacing) -> Option<Element> {
        let camera = ElementFactory::make("avfvideosrc").build().ok()?;
        // Only the iOS build of the element has the properties.
        if camera.has_property("position") {
            let position = match facing {
                CameraFacing::Front => "front",
                CameraFacing::Back => "back",
            };
            camera.set_property_from_str("position", position);
        }
        // As the app is nearly always. The element looks at it only when it opens, so the picture lies
        // on its side for the others while the phone is held sideways.
        if camera.has_property("orientation") {
            camera.set_property_from_str("orientation", "portrait");
        }
        Some(camera)
    }
}

/// The sound goes another way from now on. The engine looks when it hears that devices changed.
pub fn sound_moved() {
    SOUND_WAY.fetch_add(1, Ordering::AcqRel);
}

/// Stops the running call's speaker while iOS has the sound, or starts it again. iOS stops the unit
/// under it and never starts it by itself, and the call's sound would wait for it forever.
pub fn hold_speaker(is_held: bool) {
    let speaker = SPEAKER.lock().unwrap_or_else(PoisonError::into_inner);
    if let Some(speaker) = speaker.upgrade() {
        let state = if is_held {
            State::Paused
        } else {
            State::Playing
        };
        // A speaker that does not start again is silent, as it would be without this.
        let _ = speaker.set_state(state);
    }
}

/// The element sets up the app's one audio session when it opens, unless it is told not to: it would
/// undo the category and the route that Swift chose for the call.
fn audio_device(element: &str) -> Option<Element> {
    let device = ElementFactory::make(element).build().ok()?;
    // Only the iOS build of the element has the property.
    if device.has_property("configure-session") {
        device.set_property("configure-session", false);
    }
    Some(device)
}
