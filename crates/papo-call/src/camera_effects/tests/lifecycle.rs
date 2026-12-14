//! Selection, quality, cancellation and capture ownership across the SDK and processor.

use super::*;

fn quality(client: &Client, policy: CameraEffectQuality) {
    client
        .block_on(client.handle().set_camera_effect_quality(policy))
        .unwrap()
        .unwrap();
}

#[test]
fn quality_is_live_and_persists_independently_of_the_background() {
    let dir = tempfile::tempdir().unwrap();
    {
        let (client, effects) = open(dir.path());
        let capture = effects.open();
        let caps = caps("NV12", 64, "bt601");
        let mut processor = Processor::default();
        select(&client, CameraBackground::Blur(40));
        for (index, policy, expected) in [
            (0, CameraEffectQuality::Light, Status::Light),
            (1, CameraEffectQuality::Auto, Status::Full),
            (2, CameraEffectQuality::Full, Status::Full),
            (3, CameraEffectQuality::Light, Status::Light),
        ] {
            let old = capture.current().unwrap();
            quality(&client, policy);
            let state = capture.current().unwrap();
            assert_eq!(state.quality, policy);
            if policy != old.quality {
                assert!(!capture.accepts(old.revision()));
            }
            assert!(matches!(state.background, CameraBackground::Blur(40)));
            assert_eq!(
                processor.frame(&state, &caps, &mut frame(64, index)),
                Ok(expected)
            );
            assert_eq!(
                processor.active.as_ref().unwrap().model.runs,
                index as usize + 1
            );
        }
        select(&client, CameraBackground::Off);
        quality(&client, CameraEffectQuality::Full);
        assert_eq!(capture.current().unwrap().status, Status::Idle);
    }
    let (_client, effects) = open(dir.path());
    let state = effects.open().current().unwrap();
    assert_eq!(state.quality, CameraEffectQuality::Full);
    assert!(matches!(state.background, CameraBackground::Off));
}

#[test]
fn blur_changes_and_photo_resize_keep_the_model_and_decode_only_once() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    let capture = effects.open();
    quality(&client, CameraEffectQuality::Full);
    let mut processor = Processor::default();
    for (i, strength) in [25, 75, 33].into_iter().enumerate() {
        select(&client, CameraBackground::Blur(strength));
        let state = capture.current().unwrap();
        processor
            .frame(&state, &caps("NV12", 64, "bt601"), &mut frame(64, i as u64))
            .unwrap();
        let active = processor.active.as_ref().unwrap();
        assert_eq!(active.model.runs, i + 1);
        assert!(
            matches!(active.pipeline.as_ref().unwrap().background(), Background::Blur { strength: s } if *s == strength)
        );
    }
    let jpeg = include_bytes!("../../../backgrounds/hills.jpg").as_slice();
    select(&client, CameraBackground::Custom(jpeg.into()));
    let mut original = None;
    for (i, width, color) in [(4, 64, "bt601"), (5, 80, "bt601"), (6, 80, "bt709")] {
        let state = capture.current().unwrap();
        process_ready(
            &mut processor,
            &state,
            &caps("NV12", width, color),
            &mut frame(width as usize, i),
        )
        .unwrap();
        let active = processor.active.as_ref().unwrap();
        assert_eq!(active.model.runs, i as usize);
        let pipeline = active.pipeline.as_ref().unwrap();
        assert_eq!(pipeline.size(), (width as u32, 64));
        let Background::Image(image) = pipeline.background() else {
            panic!("missing image")
        };
        assert!(Arc::ptr_eq(
            original.get_or_insert_with(|| image.clone()),
            image
        ));
    }
}

#[test]
fn superseded_image_work_cannot_publish_after_blur_retry_or_device_takeover() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    let caps = caps("NV12", 64, "bt601");
    let first = Arc::new(effects.open_preview().unwrap());
    let mut processor = Processor::default();
    select(&client, CameraBackground::Custom(Arc::from([1, 2, 3])));
    let stale = first.current().unwrap();
    assert_eq!(
        processor.frame(&stale, &caps, &mut frame(64, 0)),
        Err(Status::Loading)
    );
    select(&client, CameraBackground::Blur(50));
    let state = first.current().unwrap();
    assert!(processor.frame(&state, &caps, &mut frame(64, 1)).is_ok());
    first.report(stale.revision(), Status::InvalidImage);
    assert_ne!(first.current().unwrap().status, Status::InvalidImage);
    select(&client, CameraBackground::Dusk);
    let state = first.current().unwrap();
    assert_eq!(
        processor.frame(&state, &caps, &mut frame(64, 2)),
        Err(Status::Loading)
    );
    select(&client, CameraBackground::Hills);
    let state = first.current().unwrap();
    process_ready(&mut processor, &state, &caps, &mut frame(64, 3)).unwrap();
    assert!(matches!(
        processor.active.as_ref().unwrap().selected,
        CameraBackground::Hills
    ));
    let mut queued = frame(64, 4);
    assert!(delivery::mark(queued.make_mut(), &first, state.revision()));
    let next = Arc::new(effects.open());
    assert!(!delivery::preview(&queued, &next));
    assert!(!delivery::handoff(queued.make_mut(), &next));
    drop(processor);
    drop(first);
    let mut reopened = Processor::default();
    let state = next.current().unwrap();
    process_ready(&mut reopened, &state, &caps, &mut frame(64, 0)).unwrap();
    assert_eq!(reopened.active.as_ref().unwrap().model.runs, 1);
}

#[test]
fn cancelled_resize_can_return_to_its_original_size_and_failures_release_resources() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    select(&client, CameraBackground::Hills);
    let state = effects.open().current().unwrap();
    let mut processor = Processor::default();
    for width in [64, 80] {
        assert_eq!(
            processor.frame(
                &state,
                &caps("NV12", width, "bt601"),
                &mut frame(width as usize, 0)
            ),
            Err(Status::Loading)
        );
    }
    let original = caps("NV12", 64, "bt601");
    process_ready(&mut processor, &state, &original, &mut frame(64, 1)).unwrap();
    let mut missing = frame(64, 2);
    missing.make_mut().set_pts(None);
    assert_eq!(
        processor.frame(&state, &original, &mut missing),
        Err(Status::Failed)
    );
    assert!(processor.active.is_none());
}

#[test]
fn a_new_background_forces_a_fresh_light_mask_even_at_short_intervals() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    let capture = effects.open();
    quality(&client, CameraEffectQuality::Light);
    let mut processor = Processor::default();
    let caps = caps("NV12", 64, "bt601");
    for (seq, choice) in [
        CameraBackground::Hills,
        CameraBackground::Blur(30),
        CameraBackground::Dusk,
    ]
    .into_iter()
    .enumerate()
    {
        select(&client, choice);
        process_ready(
            &mut processor,
            &capture.current().unwrap(),
            &caps,
            &mut frame(64, seq as u64),
        )
        .unwrap();
        assert_eq!(processor.active.as_ref().unwrap().model.runs, seq + 1);
    }
}

#[test]
fn duplicates_keep_their_ticket_until_selection_or_capture_changes() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    select(&client, CameraBackground::Blur(30));
    let capture = Arc::new(effects.open());
    let graph = gst::parse::launch(
        "appsrc name=src format=time ! videorate name=rate ! video/x-raw,framerate=30/1 ! appsink name=out sync=false async=false"
    ).unwrap().downcast::<gst::Pipeline>().unwrap();
    let src = graph.by_name("src").unwrap().downcast::<AppSrc>().unwrap();
    let out = graph.by_name("out").unwrap().downcast::<AppSink>().unwrap();
    install(&graph.by_name("rate").unwrap(), capture.clone()).unwrap();
    src.set_caps(Some(&caps("NV12", 64, "bt601")));
    graph.set_state(gst::State::Playing).unwrap();
    for seq in [0, 10] {
        src.push_buffer(frame(64, seq)).unwrap();
    }
    src.end_of_stream().unwrap();
    let mut repeated = Vec::new();
    while let Some(sample) = out.try_pull_sample(gst::ClockTime::from_seconds(3)) {
        repeated.push(sample.buffer_owned().unwrap());
    }
    graph.set_state(gst::State::Null).unwrap();
    assert!(repeated.len() > 2);
    assert!(
        repeated
            .iter()
            .all(|frame| delivery::preview(frame, &capture))
    );
    select(&client, CameraBackground::Off);
    for mut frame in repeated {
        assert!(!delivery::preview(&frame, &capture));
        assert!(!delivery::handoff(frame.make_mut(), &capture));
    }
}
