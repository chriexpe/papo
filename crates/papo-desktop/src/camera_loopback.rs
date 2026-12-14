//! Native Linux virtual cameras missing from `PipeWire`. Probe metadata on a blocking
//! worker. Only a device returned by the provider can supply a source, never a saved path.

use gstreamer::{self as gst, prelude::*};
use papo_call::{CameraDevice, CameraDeviceId};
use std::sync::atomic::{AtomicBool, Ordering};
use std::{fs, path::Path};

const VIRTUAL_VIDEO: &str = "/sys/devices/virtual/video4linux";
const ID_PREFIX: &str = "v4l2loopback:";

pub(crate) fn present() -> bool {
    fs::read_dir(VIRTUAL_VIDEO).is_ok_and(|entries| {
        entries
            .flatten()
            .any(|entry| entry.path().join("name").is_file())
    })
}

pub(crate) fn is_loopback(id: &CameraDeviceId) -> bool {
    id.as_str().starts_with(ID_PREFIX)
}

#[derive(Debug)]
pub(crate) struct Loopback {
    pub(crate) camera: CameraDevice,
    device: gst::Device,
}

/// Probe the provider directly. A loopback can have a stale udev output-only flag until
/// its first producer connects. The driver's current capture capability is authoritative.
pub(crate) fn list() -> Vec<Loopback> {
    if papo_call::init_gstreamer().is_err() {
        return Vec::new();
    }
    let Some(provider) = gst::DeviceProviderFactory::by_name("v4l2deviceprovider") else {
        return Vec::new();
    };
    provider
        .devices()
        .iter()
        .filter_map(|device| {
            if !device.has_classes("Video/Source") {
                return None;
            }
            let properties = device.properties()?;
            let camera = identify(&properties)?;
            Some(Loopback {
                camera,
                device: device.clone(),
            })
        })
        .collect()
}

fn identify(properties: &gst::StructureRef) -> Option<CameraDevice> {
    if properties.get::<&str>("v4l2.device.driver").ok()? != "v4l2 loopback" {
        return None;
    }
    let bus = properties.get::<&str>("v4l2.device.bus_info").ok()?;
    let name = properties.get::<&str>("v4l2.device.card").ok()?;
    Some(CameraDevice {
        id: CameraDeviceId::from_stored(format!("{ID_PREFIX}{bus}:{name}")),
        name: name.to_owned(),
    })
}

/// Only the default can pick the first camera. Don't silently replace a disconnected choice.
pub(crate) fn open(cameras: &[Loopback], chosen: Option<&CameraDeviceId>) -> Option<gst::Element> {
    let source = match chosen {
        Some(id) => cameras.iter().find(|source| &source.camera.id == id)?,
        None => cameras.first()?,
    };
    let element = source.device.create_element(None).ok()?;
    if element.factory()?.name() != "v4l2src" {
        return None;
    }
    let device_path = element.property::<Option<String>>("device")?;
    let node = Path::new(VIRTUAL_VIDEO).join(Path::new(&device_path).file_name()?);
    let expected = source.camera.name.clone();
    // A removed virtual camera's /dev/videoN can be reassigned before the worker
    // opens it. Check the opened card and its virtual node before releasing pixels.
    let rejected = AtomicBool::new(false);
    element.static_pad("src")?.add_probe(
        gst::PadProbeType::BUFFER | gst::PadProbeType::BUFFER_LIST,
        move |pad, _| {
            if rejected.load(Ordering::Relaxed) {
                return gst::PadProbeReturn::Drop;
            }
            let Some(camera) = pad.parent_element() else {
                return gst::PadProbeReturn::Drop;
            };
            if camera.property::<Option<String>>("device-name").as_ref() == Some(&expected)
                && fs::read_to_string(node.join("name"))
                    .is_ok_and(|name| name.trim_end() == expected)
            {
                return gst::PadProbeReturn::Remove;
            }
            rejected.store(true, Ordering::Relaxed);
            gst::element_error!(
                camera,
                gst::ResourceError::NotFound,
                ("Virtual camera changed")
            );
            gst::PadProbeReturn::Drop
        },
    )?;
    Some(element)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_loopback_devices_get_a_native_identity() {
        papo_call::init_gstreamer().unwrap();
        let mut properties = gst::Structure::builder("camera")
            .field("v4l2.device.bus_info", "platform:v4l2loopback-000")
            .field("v4l2.device.card", "Virtual camera")
            .field("v4l2.device.driver", "uvcvideo")
            .build();
        assert!(identify(&properties).is_none());
        properties.set("v4l2.device.driver", "v4l2 loopback");
        let camera = identify(&properties).unwrap();
        properties.set("device.path", "/dev/video7");
        assert_eq!(identify(&properties), Some(camera));
    }

    #[test]
    #[ignore = "requests real camera access and previews the named virtual camera locally"]
    fn live_loopback_preview() {
        use crate::{call_devices::CallDevices, camera_portal, camera_source::CameraAccess};
        use papo_call::{CpuVideoDestination, GstreamerMediaFactory, ReceiveSlots};
        use papo_sdk::{
            CameraBackground, CameraEffectStatus, Client, ClientConfig, DataRoot, Uuid,
            VideoDestinationId, VideoKind, VideoTarget, secret::test_store::ScriptedSecretStore,
        };
        use std::{
            sync::Arc,
            time::{Duration, Instant},
        };

        let name = std::env::var("PAPO_TEST_LOOPBACK_CAMERA").unwrap();
        let devices = Arc::new(CallDevices::new(None, None, None));
        let factory = Arc::new(GstreamerMediaFactory::new(
            devices.clone(),
            ReceiveSlots::default(),
        ));
        let root = tempfile::tempdir().unwrap();
        let client = Client::open(
            DataRoot::new(root.path()),
            Arc::new(ScriptedSecretStore::default()),
            ClientConfig {
                media_engine: Some(factory.clone()),
                ..ClientConfig::default()
            },
        )
        .unwrap();
        let source = devices.camera();
        assert!(source.begin_asking());
        let access = client
            .block_on(async {
                let connection = zbus::Connection::session().await.unwrap();
                camera_portal::ask(&connection).await
            })
            .unwrap();
        assert!(matches!(access, CameraAccess::Loopback(_)), "{access:?}");
        source.answered(access).unwrap();
        let camera = source
            .list()
            .unwrap()
            .into_iter()
            .find(|device| device.name == name)
            .unwrap();
        source.choose(Some(camera.id.as_str().to_owned()));
        let effects = client.handle().camera_effects().unwrap();
        let preview = Arc::new(CpuVideoDestination::new(
            VideoDestinationId::from_raw(1),
            VideoTarget {
                participant: Uuid::nil(),
                kind: VideoKind::Camera,
            },
        ));
        let test = factory.device_tests().test_camera(preview.clone(), |_| {});
        for background in [
            CameraBackground::Off,
            CameraBackground::Blur(55),
            CameraBackground::Hills,
        ] {
            let off = matches!(background, CameraBackground::Off);
            client
                .block_on(client.handle().set_camera_background(background))
                .unwrap()
                .unwrap();
            let deadline = Instant::now() + Duration::from_secs(8);
            let mut frames = 0;
            while frames < 5 {
                assert!(
                    !preview.is_revoked() && Instant::now() < deadline,
                    "preview failed or timed out"
                );
                if let Some(frame) = preview.take() {
                    assert!(frame.pack_nv12().is_ok());
                    if off
                        || matches!(
                            effects.borrow().status,
                            CameraEffectStatus::Full | CameraEffectStatus::Light
                        )
                    {
                        frames += 1;
                    }
                }
                std::thread::sleep(Duration::from_millis(10));
            }
        }
        drop(test);
        let deadline = Instant::now() + Duration::from_secs(5);
        while !preview.is_revoked() {
            assert!(Instant::now() < deadline);
            std::thread::sleep(Duration::from_millis(20));
        }
    }
}
