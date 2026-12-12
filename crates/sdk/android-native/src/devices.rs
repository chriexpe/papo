//! The Android host's call devices: the communication-stream speaker, so Android's
//! communication routing (earpiece, speaker, wired, USB, Bluetooth) carries the call. The
//! microphone and camera stay papo-call's platform defaults; device choice and audio focus are
//! Kotlin's (`CallAudio`).
use gstreamer::{Element, ElementFactory, prelude::*};
use papo_call::MediaDevices;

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
}
