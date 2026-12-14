//! Background controls in the production Voice and video page, without opening a camera.

use super::{FRAME_S, Shell, app, navigation::click, settings::open, tree};
use crate::{
    settings::RowId,
    shell::camera_effects::{BackgroundRow, Choice, Picture},
};
use papo_sdk::{CameraBackground, CameraImageId};
use rune::{Key, KeyEvent, Mods, Pixels};

fn pictures() -> Vec<Picture> {
    [
        (Choice::Hills, CameraBackground::Hills),
        (Choice::Dusk, CameraBackground::Dusk),
        (
            Choice::Saved(CameraImageId::of(&[1])),
            CameraBackground::Hills,
        ),
    ]
    .into_iter()
    .map(|(choice, background)| {
        let photo = papo_call::camera_background_thumbnail(&background).unwrap();
        let pixels = Pixels::new();
        pixels.set(photo.width(), photo.height(), photo.into_raw());
        Picture {
            choice,
            pixels: Some(pixels),
        }
    })
    .collect()
}

fn show(shell: &mut Shell, choice: Choice) {
    shell.voice.effects = BackgroundRow::for_test(choice, pictures());
}

#[test]
fn blur_has_an_exact_percentage_and_cancelling_the_drag_restores_it() {
    let mut rt = app();
    show(&mut rt.state, Choice::Blur);
    open(&mut rt);
    click(&mut rt, "settings-nav-Voice");
    let slider = RowId::CameraBlur.key();
    assert!(tree(&rt).contains("37%"));
    super::settles(&mut rt);
    let [x, y, w, h] = rt.presented(&slider).unwrap().0;
    let [_, top, _, height] = rt.presented("settings-body").unwrap().0;
    assert!(
        y >= top && y + h <= top + height,
        "slider at {y} in {top} + {height}"
    );
    rt.pointer_down(x + 14.0, y + h / 2.0);
    rt.frame(FRAME_S);
    rt.pointer_move(x + w / 2.0, y + h / 2.0);
    rt.frame(FRAME_S);
    assert_eq!(rt.state.voice.effects.draft, Some(50));
    rt.key(KeyEvent {
        key: Key::Escape,
        mods: Mods::default(),
    });
    rt.frame(FRAME_S);
    assert!(rt.state.voice.effects.draft.is_none());
    assert!(tree(&rt).contains("37%"));
}

#[test]
fn saved_images_stay_on_the_page_and_only_inactive_ones_can_be_removed() {
    let mut rt = app();
    let choice = Choice::Saved(CameraImageId::of(&[1]));
    show(&mut rt.state, choice);
    open(&mut rt);
    click(&mut rt, "settings-nav-Voice");
    let key = format!("camera-background-{choice:?}");
    assert!(rt.find("camera-background-add").is_some());
    assert!(rt.find("camera-background-Hills").is_some());
    assert!(rt.find("camera-background-Dusk").is_some());
    assert!(rt.find(&key).is_some());
    assert!(rt.find(&RowId::CameraBlur.key()).is_none());
    assert!(rt.find(&format!("{key}-remove")).is_none());
    rt.update(|shell, _| show(shell, Choice::Off));
    rt.frame(FRAME_S);
    assert!(rt.find(&format!("{key}-remove")).is_some());
    click(&mut rt, &key);
    assert!(
        rt.find(&format!("{key}-remove")).is_none(),
        "the pending selection is protected"
    );
    click(&mut rt, "camera-background-Off");
    assert!(rt.find(&format!("{key}-remove")).is_some());
}

#[test]
fn only_testing_expands_the_camera_and_stop_sits_above_the_picture() {
    let (mut rt, _inbox) = super::call_camera::with_camera(true);
    show(&mut rt.state, Choice::Hills);
    rt.update(Shell::open_voice_settings);
    super::settles(&mut rt);
    let picture = "settings-camera-preview";
    let button = "settings-test-camera";
    let compact = rt.presented(picture).unwrap().0;
    assert_eq!(&compact[2..], &[256.0, 144.0]);
    click(&mut rt, button);
    super::settles(&mut rt);
    let [x, y, w, h] = rt.presented(picture).unwrap().0;
    let [bx, by, bw, bh] = rt.presented(button).unwrap().0;
    let [left, _, width, _] = rt.presented(&RowId::CameraBackground.key()).unwrap().0;
    let inset = crate::design::settings::ROW_INSET_PT;
    assert!((x - left - inset).abs() < 1.0 && (w - width + 2.0 * inset).abs() < 1.0);
    assert!(w > compact[2] && (h - w * 9.0 / 16.0).abs() < 1.0);
    assert!(by + bh <= y && (bx + bw - x - w).abs() < 1.0);
    assert!(tree(&rt).contains("Stop the test"));
    click(&mut rt, button);
    super::settles(&mut rt);
    assert!(rt.state.voice.camera_test.is_none());
    assert_eq!(rt.presented(picture).unwrap().0, compact);
    assert!(tree(&rt).contains("Test camera"));
}
