//! The Android host's call devices: the communication-stream speaker, so Android's
//! communication routing (earpiece, speaker, wired, USB, Bluetooth) carries the call, and the
//! phone's camera through Camera2 (`camera.rs`). The microphone stays papo-call's platform
//! default; device choice and audio focus are Kotlin's (`CallAudio`).
use gstreamer::{Element, ElementFactory, prelude::*};
use papo_call::MediaDevices;
use papo_sdk::CameraFacing;

/// `OpenSL ES` plays on Android's music stream unless told otherwise, and
/// `AudioManager.setCommunicationDevice` moves only voice-communication streams.
const VOICE_STREAM: &str = "voice";

/// The devices `nativeServices` gives papo-call's one media factory.
pub struct AndroidDevices;

impl MediaDevices for AndroidDevices {
    fn speaker(&self) -> Option<Element> {
        let Ok(sink) = ElementFactory::make("openslessink").build() else {
            // Without OpenSL ES the platform's own choice still plays the call.
            return ElementFactory::make("autoaudiosink").build().ok();
        };
        if sink.has_property("stream-type") {
            sink.set_property_from_str("stream-type", VOICE_STREAM);
        }
        Some(sink)
    }

    fn camera(&self, facing: CameraFacing) -> Option<Element> {
        let facing = match facing {
            CameraFacing::Front => "front",
            CameraFacing::Back => "back",
        };
        ElementFactory::make("papocamerasrc")
            .property_from_str("facing", facing)
            .build()
            .ok()
    }

    fn camera_selection(&self) -> u64 {
        crate::camera::selection()
    }
}
