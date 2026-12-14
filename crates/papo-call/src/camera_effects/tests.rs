//! Exercises the installed processing probe with a real SDK profile, including pass-through ownership,
//! failed settings, renegotiated caps and both consumers. Real footage is opt-in.

use super::*;
use crate::GstreamerMediaFactory;
use gstreamer_app::{AppSink, AppSrc};
use gstreamer_video::{VideoFormat, VideoFrameFlags, VideoMeta};
use papo_sdk::{
    CameraEffects, Client, ClientConfig, DataRoot, MediaEngineFactory,
    secret::test_store::ScriptedSecretStore,
};

fn open(path: &std::path::Path) -> (Client, CameraEffects) {
    crate::init_gstreamer().unwrap();
    let factory = Arc::new(GstreamerMediaFactory::default());
    let effects = factory.camera_effects().unwrap();
    let client = Client::open(
        DataRoot::new(path),
        Arc::new(ScriptedSecretStore::default()),
        ClientConfig {
            media_engine: Some(factory),
            ..ClientConfig::default()
        },
    )
    .unwrap();
    (client, effects)
}

fn select(client: &Client, background: CameraBackground) {
    client
        .block_on(client.handle().set_camera_background(background))
        .unwrap()
        .unwrap();
}

fn caps(format: &str, width: i32, color: &str) -> gst::Caps {
    gst::Caps::builder("video/x-raw")
        .field("width", width)
        .field("height", 64i32)
        .field("format", format)
        .field("colorimetry", color)
        .field("framerate", gst::Fraction::new(30, 1))
        .build()
}

fn frame(width: usize, seq: u64) -> gst::Buffer {
    let mut bytes = vec![128; width * 64 * 3 / 2];
    bytes[..width * 64].fill(16);
    let mut buffer = gst::Buffer::from_mut_slice(bytes);
    buffer
        .get_mut()
        .unwrap()
        .set_pts(gst::ClockTime::from_mseconds(seq * 33));
    buffer
}

#[test]
fn switching_and_failure_are_shared_by_both_arms_and_recover_without_reopening() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    let changes = effects.subscribe();
    let graph = gst::parse::launch(
        "appsrc name=src format=time ! tee name=tee \
         tee. ! queue ! appsink name=preview sync=false async=false \
         tee. ! queue ! appsink name=send sync=false async=false",
    )
    .unwrap()
    .downcast::<gst::Pipeline>()
    .unwrap();
    let src = graph.by_name("src").unwrap().downcast::<AppSrc>().unwrap();
    let sinks =
        ["preview", "send"].map(|name| graph.by_name(name).unwrap().downcast::<AppSink>().unwrap());
    let capture = Arc::new(effects.open());
    install(&graph.by_name("tee").unwrap(), capture.clone()).unwrap();
    src.set_caps(Some(&caps("NV12", 64, "bt601")));
    graph.set_state(gst::State::Playing).unwrap();
    let push = |input: gst::Buffer| {
        let time = input.pts();
        src.push_buffer(input).unwrap();
        let samples = sinks.each_ref().map(|sink| {
            sink.try_pull_sample(gst::ClockTime::from_seconds(5))
                .unwrap()
        });
        let output = samples[0].buffer_owned().unwrap();
        assert_eq!(output.pts(), time);
        assert_eq!(output.as_ptr(), samples[1].buffer().unwrap().as_ptr());
        output
    };
    let original = frame(64, 0);
    let mut off = push(original.clone());
    assert_eq!(
        off.peek_memory(0).as_ptr(),
        original.peek_memory(0).as_ptr()
    );
    assert!(delivery::handoff(off.make_mut(), &capture));
    select(&client, CameraBackground::Hills);
    assert!(!delivery::preview(&off, &capture));
    assert!(!delivery::handoff(off.make_mut(), &capture));
    let mut replaced = push(frame(64, 1));
    assert_eq!(changes.borrow().status, Status::Loading);
    while changes.borrow().status == Status::Loading {
        assert_eq!(&replaced.map_readable().unwrap()[..4096], &[16; 4096]);
        replaced = push(frame(64, 1));
    }
    assert!(delivery::preview(&replaced, &capture));
    assert!(delivery::handoff(replaced.make_mut(), &capture));
    assert!(
        replaced.map_readable().unwrap()[..4096]
            .iter()
            .any(|&y| y > 40)
    );
    assert_eq!(changes.borrow().status, Status::Full);
    select(&client, CameraBackground::Custom(Arc::from([0, 1, 2])));
    assert!(!delivery::handoff(replaced.make_mut(), &capture));
    for index in [2, 3] {
        let mut bright = frame(64, index);
        bright.make_mut().map_writable().unwrap().fill(204);
        let mut safe = push(bright.clone());
        while changes.borrow().status == Status::Loading {
            assert_eq!(&safe.map_readable().unwrap()[..4096], &[16; 4096]);
            safe = push(bright.clone());
        }
        let pixels = safe.map_readable().unwrap();
        assert_eq!(&pixels[..4096], &[16; 4096]);
        assert_eq!(&pixels[4096..], &[128; 2048]);
        assert_eq!(changes.borrow().status, Status::InvalidImage);
    }
    src.set_caps(Some(&caps("I420", 80, "bt709")));
    select(&client, CameraBackground::Blur(75));
    let converted = push(frame(80, 4));
    assert!(delivery::preview(&converted, &capture));
    assert_eq!(changes.borrow().status, Status::Full);
    let mut truncated = frame(1, 5);
    truncated.make_mut().map_writable().unwrap().fill(204);
    let safe = push(truncated);
    assert_eq!(safe.size(), 80 * 64 * 3 / 2);
    assert_eq!(safe.map_readable().unwrap()[0], 16);
    assert_eq!(changes.borrow().status, Status::Failed);
    select(&client, CameraBackground::Off);
    let _ = push(frame(80, 6));
    assert_eq!(changes.borrow().status, Status::Idle);
    graph.set_state(gst::State::Null).unwrap();
}

#[test]
fn padded_planes_keep_the_offsets_and_process_every_visible_row() {
    crate::init_gstreamer().unwrap();
    let mut pixels = Pixels::new(&caps("NV12", 64, "bt601")).unwrap();
    let mut data = gst::Buffer::from_mut_slice(vec![128; 96 * 80 + 32]);
    let buf = data.get_mut().unwrap();
    VideoMeta::add_full(
        buf,
        VideoFrameFlags::empty(),
        VideoFormat::Nv12,
        64,
        64,
        &[8, 64 * 80 + 24],
        &[80, 80],
    )
    .unwrap();
    let mut pipeline = Pipeline::new(
        64,
        64,
        Background::Image(Arc::new(BackgroundImage::from_rgb(
            decode_background(&CameraBackground::Hills)
                .unwrap()
                .into_rgb8(),
        ))),
    )
    .unwrap();
    let mut model = Selfie::new(ModelShape::Landscape).unwrap();
    assert!(pixels.apply(buf, |frame| {
        pipeline.process(frame, Duration::ZERO, &mut model).is_ok()
    }));
    let bytes = buf.map_readable().unwrap();
    for (offset, rows) in [(8, 64), (64 * 80 + 24, 32)] {
        for y in 0..rows {
            let start = offset + y * 80;
            assert_ne!(&bytes[start..start + 64], &[128; 64]);
        }
    }
}

#[test]
fn a_profile_restores_the_image_before_capture_and_forgets_it_when_disabled() {
    let dir = tempfile::tempdir().unwrap();
    {
        let (client, _) = open(dir.path());
        select(
            &client,
            CameraBackground::Custom(Arc::from(
                include_bytes!("../../backgrounds/dusk.jpg").as_slice(),
            )),
        );
    }
    {
        let (client, effects) = open(dir.path());
        let state = effects.open().current().unwrap();
        assert!(
            matches!(state.background,CameraBackground::Custom(ref bytes) if bytes.as_ref()==include_bytes!("../../backgrounds/dusk.jpg"))
        );
        select(&client, CameraBackground::Off);
    }
    let (_client, effects) = open(dir.path());
    assert!(matches!(
        effects.open().current().unwrap().background,
        CameraBackground::Off
    ));
}

// Direct processor tests wait for a worker by resubmitting the untouched input.
// The installed probe instead emits black while loading.
fn process_ready(
    processor: &mut Processor,
    state: &CameraEffectState,
    caps: &gst::Caps,
    buffer: &mut gst::Buffer,
) -> Result<Status, Status> {
    loop {
        match processor.frame(state, caps, buffer) {
            Err(Status::Loading) => std::thread::yield_now(),
            result => return result,
        }
    }
}

pub(super) mod benchmark;
mod color;
mod lifecycle;
mod timing;

#[test]
fn an_i420_capture_survives_preview_conversion_and_the_publishing_handoff() {
    use crate::{
        CpuVideoDestination, camera_capture::CameraCapture, synthetic_camera::synthetic_camera,
    };
    use papo_sdk::{Uuid, VideoDestinationId, VideoKind, VideoTarget};

    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    select(&client, CameraBackground::Dusk);
    let mut capture =
        CameraCapture::open(synthetic_camera().unwrap(), "I420", effects.open(), None).unwrap();
    let destination = Arc::new(CpuVideoDestination::new(
        VideoDestinationId::from_raw(1),
        VideoTarget {
            participant: Uuid::nil(),
            kind: VideoKind::Camera,
        },
    ));
    client
        .block_on(capture.preview_to(destination.clone()))
        .unwrap()
        .unwrap();
    let graph = gst::parse::launch(
        "appsrc name=input format=time is-live=true do-timestamp=true ! queue name=pending ! appsink name=sent sync=false async=false max-buffers=1 drop=true",
    ).unwrap().downcast::<gst::Pipeline>().unwrap();
    let input = graph
        .by_name("input")
        .unwrap()
        .downcast::<AppSrc>()
        .unwrap();
    let sent = graph
        .by_name("sent")
        .unwrap()
        .downcast::<AppSink>()
        .unwrap();
    delivery::guard(&graph.by_name("pending").unwrap()).unwrap();
    graph.set_state(gst::State::Playing).unwrap();
    capture.publish_to(&input).unwrap();
    let mut preview = None;
    for _ in 0..30 {
        let sample = sent
            .try_pull_sample(gst::ClockTime::from_seconds(3))
            .unwrap();
        assert_eq!(
            sample
                .caps()
                .unwrap()
                .structure(0)
                .unwrap()
                .get::<&str>("format")
                .unwrap(),
            "I420"
        );
        preview = destination.take();
        if preview.is_some() && effects.subscribe().borrow().status == Status::Full {
            break;
        }
    }
    client.block_on(capture.stop_publishing()).unwrap();
    graph.set_state(gst::State::Null).unwrap();
    assert_eq!(effects.subscribe().borrow().status, Status::Full);
    assert!(preview.unwrap().pack_nv12().is_ok());
}

#[test]
fn library_and_blur_survive_switches_and_restart_without_turning_on_video() {
    let dir = tempfile::tempdir().unwrap();
    let first: Arc<[u8]> = include_bytes!("../../backgrounds/hills.jpg")
        .as_slice()
        .into();
    let second: Arc<[u8]> = include_bytes!("../../backgrounds/dusk.jpg")
        .as_slice()
        .into();
    let id = {
        let (client, _) = open(dir.path());
        let handle = client.handle();
        let mut ids = Vec::new();
        for bytes in [&first, &second, &first] {
            let id = client
                .block_on(handle.save_camera_image(bytes.clone()))
                .unwrap()
                .unwrap()
                .unwrap();
            ids.push(id);
            select(&client, CameraBackground::Custom(bytes.clone()));
        }
        assert_eq!(ids[0], ids[2]);
        select(&client, CameraBackground::Blur(37));
        select(&client, CameraBackground::Off);
        ids[0]
    };
    let (client, effects) = open(dir.path());
    let state = effects.open().current().unwrap();
    assert!(matches!(state.background, CameraBackground::Off));
    assert_eq!(state.last_blur, Some(37));
    let handle = client.handle();
    client
        .block_on(async {
            assert_eq!(
                handle.saved_camera_images().await.unwrap(),
                [id, papo_sdk::CameraImageId::of(&second)]
            );
            assert_eq!(handle.saved_camera_image(id).await.unwrap(), Some(first));
            handle.remove_camera_image(id).await.unwrap();
            assert!(handle.saved_camera_image(id).await.unwrap().is_none());
            assert_eq!(
                handle.saved_camera_images().await.unwrap(),
                [papo_sdk::CameraImageId::of(&second)]
            );
        })
        .unwrap();
}

#[test]
fn thumbnails_require_a_decodable_camera_image() {
    for mode in [CameraBackground::Hills, CameraBackground::Dusk] {
        assert_eq!(
            camera_background_thumbnail(&mode).unwrap().dimensions(),
            (192, 108)
        );
    }
    assert!(camera_background_thumbnail(&CameraBackground::Custom(Arc::from([0, 1]))).is_none());
}

#[test]
fn a_thin_transparent_image_cannot_reveal_hidden_colour_or_expand_before_cropping() {
    let hidden = image::RgbaImage::from_pixel(1, 8192, image::Rgba([255, 32, 0, 0]));
    let mut bytes = std::io::Cursor::new(Vec::new());
    hidden
        .write_to(&mut bytes, image::ImageFormat::Png)
        .unwrap();
    let background = CameraBackground::Custom(bytes.into_inner().into());
    let preview = camera_background_thumbnail(&background).unwrap();
    assert_eq!(preview.dimensions(), (192, 108));
    assert!(preview.pixels().all(|p| p.0 == [0, 0, 0, 255]));
    assert!(
        decode_background(&background)
            .unwrap()
            .into_rgb8()
            .pixels()
            .all(|p| p.0 == [0, 0, 0])
    );
}
