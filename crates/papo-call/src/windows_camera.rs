//! Windows cameras. Enumeration reads Media Foundation identifiers through
//! GStreamer. Only starting a chosen source captures any frames.

use gst::prelude::*;
use gstreamer as gst;

/// Media Foundation device path, stable across changes to the device order.
#[derive(Clone, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct CameraDeviceId(String);

impl CameraDeviceId {
    /// Restores an id a host stored earlier.
    #[must_use]
    pub fn from_stored(stored: String) -> Self {
        Self(stored)
    }

    /// The id as text, for the host to store.
    #[must_use]
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

/// A camera available to the current process.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CameraDevice {
    /// Stable identity, for choosing it.
    pub id: CameraDeviceId,
    /// The name the system gives it, to show as is.
    pub name: String,
}

/// Lists video sources without opening a capture stream. Call off the UI thread.
#[must_use]
pub fn list_cameras() -> Vec<CameraDevice> {
    if crate::init_gstreamer().is_err() {
        return Vec::new();
    }
    let monitor = gst::DeviceMonitor::new();
    if monitor.add_filter(Some("Video/Source"), None).is_none() || monitor.start().is_err() {
        return Vec::new();
    }
    let cameras = monitor
        .devices()
        .iter()
        .filter_map(|device| {
            let source = device.create_element(None).ok()?;
            if source.factory()?.name() != "mfvideosrc" {
                return None;
            }
            let path = source.property::<Option<String>>("device-path")?;
            Some(CameraDevice {
                id: CameraDeviceId(path),
                name: device.display_name().to_string(),
            })
        })
        .collect();
    monitor.stop();
    cameras
}

/// Opens the chosen camera by path. Only an explicit default choice may
/// fall back to another device.
#[must_use]
pub fn open_camera(id: Option<&CameraDeviceId>) -> Option<gst::Element> {
    crate::init_gstreamer().ok()?;
    let Some(id) = id else {
        return crate::platform::system_camera(papo_sdk::CameraFacing::Front);
    };
    let source = crate::pipeline::element("mfvideosrc").ok()?;
    source.set_property("device-path", id.as_str());
    Some(source)
}
