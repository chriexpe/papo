//! Check mask continuity and resource reuse independently of camera hardware.

use super::*;

#[test]
fn discontinuities_force_light_inference_without_reloading_the_photo_or_model() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    let jpeg = include_bytes!("../../../backgrounds/hills.jpg").as_slice();
    select(&client, CameraBackground::Custom(jpeg.into()));
    let state = effects.open().current().unwrap();
    let caps = caps("NV12", 64, "bt601");
    let mut active = Active::new(&state, &caps).unwrap();
    active.quality = LevelController::new(Quality::Light, 30, false);
    let photo = |active: &Active| match active.pipeline.background() {
        Background::Image(image) => Arc::clone(image),
        _ => panic!("expected the selected photo"),
    };
    let original = photo(&active);
    let mut processor = Processor {
        active: Some(Box::new(active)),
    };
    for (seq, discont, runs) in [
        (0, false, 1),
        (1, false, 1), // Light normally skips inference at 33 ms.
        (1, false, 2), // Duplicate timestamp.
        (2, true, 3),
        (1, false, 4),
        (11, false, 5),
        (21, false, 6),
    ] {
        let mut input = frame(64, seq);
        if discont {
            input.make_mut().set_flags(gst::BufferFlags::DISCONT);
        }
        assert_eq!(
            processor.frame(&state, &caps, &mut input),
            Ok(Status::Light)
        );
        let active = processor.active.as_ref().unwrap();
        assert_eq!(active.pipeline.level(), Level::Light);
        assert_eq!(active.model.runs, runs);
        assert!(Arc::ptr_eq(&original, &photo(active)));
    }
}

struct AllForeground(ModelShape);

impl Segmenter for AllForeground {
    fn shape(&self) -> ModelShape {
        self.0
    }

    fn segment(&mut self, _: &[f32], _: Duration, mask: &mut [f32]) -> Result<(), bgmatte::Error> {
        mask.fill(1.0);
        Ok(())
    }
}

#[test]
fn only_gaps_over_250_ms_discard_the_previous_mask() {
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    select(&client, CameraBackground::Hills);
    let state = effects.open().current().unwrap();
    let caps = caps("NV12", 64, "bt601");
    let render = |gap_ms: Option<u64>| {
        let mut active = Active::new(&state, &caps).unwrap();
        if gap_ms.is_some() {
            // Identical input luma keeps smoothing at its strongest. Seed a mask
            // that disagrees with Selfie's prediction for an empty black frame.
            let mut person = AllForeground(active.model.shape());
            assert!(active.pixels.apply(frame(64, 0).make_mut(), |frame| {
                active
                    .pipeline
                    .process(frame, Duration::ZERO, &mut person)
                    .is_ok()
            }));
            active.last = Some(Duration::ZERO);
        }
        let mut output = frame(64, 0);
        active
            .process(
                Duration::from_millis(gap_ms.unwrap_or_default()),
                &mut output,
            )
            .unwrap();
        output.map_readable().unwrap().as_slice().to_vec()
    };
    let fresh = render(None);
    assert!(render(Some(250)) != fresh);
    assert!(render(Some(251)) == fresh);
}
