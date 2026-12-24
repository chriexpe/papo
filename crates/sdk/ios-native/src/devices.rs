//! The iOS host's call devices: Core Audio for the microphone and the speaker, `AVFoundation` for
//! the camera. The audio session, its route and the permissions are Swift's.
use gstreamer::{Element, ElementFactory, prelude::*};
use papo_call::MediaDevices;
use papo_sdk::CameraFacing;

/// The devices `papo_ios_native_services` gives papo-call's one media factory.
pub struct IosDevices;

impl MediaDevices for IosDevices {
    fn microphone(&self) -> Option<Element> {
        ElementFactory::make("osxaudiosrc").build().ok()
    }

    fn speaker(&self) -> Option<Element> {
        ElementFactory::make("osxaudiosink").build().ok()
    }

    fn camera(&self, facing: CameraFacing) -> Option<Element> {
        let camera = ElementFactory::make("avfvideosrc").build().ok()?;
        // Only the iOS build of the element has the property.
        if camera.has_property("position") {
            let position = match facing {
                CameraFacing::Front => "front",
                CameraFacing::Back => "back",
            };
            camera.set_property_from_str("position", position);
        }
        Some(camera)
    }
}
