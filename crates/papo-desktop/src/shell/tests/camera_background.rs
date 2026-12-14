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
