//! Floating surfaces that aren't modal hold the pointer over their whole rect
//! (`Surfaces::floating`): over an empty spot of one, nothing beneath is
//! pointed at, a press keeps it open and leaves the keyboard where the
//! surface says, and a right click opens no menu behind it. One whose press
//! does nothing offers assistive technology no action for it.

use rune::{Key, KeyEvent, Mods, Runtime};

use super::emoji_suggestions::{keys, with_gato};
use super::navigation::{click, focused};
use super::replying::conversation;
use super::update_notice::found;
use super::{FRAME_S, Shell};
use crate::design::PressedKeyboard;

/// How far apart the points tried for an empty spot are, in points.
const SPOT_STEP_PT: f32 = 4.0;

/// Presses `letter` with the primary key (Ctrl, ⌘ on macOS).
fn chord(rt: &mut Runtime<Shell>, letter: char) {
    rt.key(KeyEvent {
        key: Key::Command(letter),
        mods: crate::key_chords::primary_mods(),
    });
    rt.frame(FRAME_S);
}

/// The element the pointer is over, after resting at `(x, y)`.
fn pointed_at(rt: &mut Runtime<Shell>, (x, y): (f32, f32)) -> Option<String> {
    rt.pointer_move(x, y);
    rt.frame(FRAME_S);
    let mut hovered = None;
    rt.update(|_, tx| hovered = tx.hovered().map(str::to_owned));
    hovered
}

/// A spot of the surface keyed `key` where the pointer is over the surface
/// itself, not one of its controls.
fn empty_spot(rt: &mut Runtime<Shell>, key: &str) -> (f32, f32) {
    let [x, y, width, height] = rt
        .elements()
        .into_iter()
        .find(|element| element.key.as_deref() == Some(key))
        .map(|element| element.rect)
        .expect("the surface is drawn");
    let mut row = y + SPOT_STEP_PT / 2.0;
    while row < y + height {
        let mut column = x + SPOT_STEP_PT / 2.0;
        while column < x + width {
            if pointed_at(rt, (column, row)).as_deref() == Some(key) {
                return (column, row);
            }
            column += SPOT_STEP_PT;
        }
        row += SPOT_STEP_PT;
    }
    panic!("no spot of {key} is the surface's own: the pointer goes through it");
}

/// Presses and right-clicks an empty spot of the surface keyed `key`: it
/// stays, no menu opens, and the keyboard goes where `keyboard` says.
fn holds_the_pointer(rt: &mut Runtime<Shell>, key: &str, keyboard: PressedKeyboard) {
    let spot = empty_spot(rt, key);
    if keyboard == PressedKeyboard::TakenBySurface {
        // The surface took the keyboard when it opened; the press must take it back.
        rt.update(|_, tx| tx.focus(crate::composer::COMPOSER_KEY, false));
        rt.frame(FRAME_S);
    }
    let before = focused(rt);
    assert!(
        before.is_some(),
        "something has the keyboard to keep or give"
    );
    rt.pointer_down(spot.0, spot.1);
    rt.pointer_up(spot.0, spot.1);
    rt.frame(FRAME_S);
    assert!(rt.find(key).is_some(), "a press inside is not outside");
    match keyboard {
        PressedKeyboard::StaysWhereItWas => assert_eq!(focused(rt), before),
        PressedKeyboard::TakenBySurface => assert_eq!(focused(rt).as_deref(), Some(key)),
    }
    rt.secondary_down(spot.0, spot.1);
    rt.secondary_up(spot.0, spot.1);
    rt.frame(FRAME_S);
    assert!(
        rt.find(key).is_some(),
        "a right click inside is not outside"
    );
    assert!(
        rt.state.navigation().menu.is_none(),
        "no menu opened behind"
    );
}

#[test]
fn the_emoji_picker_holds_the_pointer_and_its_search_keeps_typing() {
    let mut rt = conversation("");
    chord(&mut rt, 'e');
    holds_the_pointer(
        &mut rt,
        crate::picker::PICKER_KEY,
        PressedKeyboard::StaysWhereItWas,
    );
    assert!(!offers_click(&rt, crate::picker::PICKER_KEY));
}

#[test]
fn the_fields_suggestions_hold_the_pointer_and_the_field_keeps_typing() {
    let mut rt = with_gato();
    keys(&mut rt, "oi :ga");
    holds_the_pointer(
        &mut rt,
        crate::composer::picker::PICKER_KEY,
        PressedKeyboard::StaysWhereItWas,
    );
    assert!(!offers_click(&rt, crate::composer::picker::PICKER_KEY));
}

#[test]
fn the_search_panel_holds_the_pointer_and_its_field_keeps_typing() {
    let mut rt = conversation("");
    chord(&mut rt, 'f');
    holds_the_pointer(
        &mut rt,
        crate::shell::search::SEARCH_PANEL_KEY,
        PressedKeyboard::StaysWhereItWas,
    );
}

#[test]
fn the_pins_panel_holds_the_pointer_and_takes_the_keyboard() {
    let mut rt = conversation("");
    rt.key(KeyEvent {
        key: Key::Command('p'),
        mods: Mods {
            cmd: true,
            ctrl: true,
            ..Mods::default()
        },
    });
    rt.frame(FRAME_S);
    holds_the_pointer(
        &mut rt,
        crate::shell::pins::PINS_PANEL_KEY,
        PressedKeyboard::TakenBySurface,
    );
}

#[test]
fn the_update_panel_holds_the_pointer_and_takes_the_keyboard() {
    let mut rt = conversation("");
    found(&mut rt, "2.0.1");
    click(&mut rt, crate::shell::update_panel::UPDATE_PILL_KEY);
    holds_the_pointer(
        &mut rt,
        crate::shell::update_panel::UPDATE_PANEL_KEY,
        PressedKeyboard::TakenBySurface,
    );
}

#[test]
fn a_notice_holds_the_pointer() {
    let mut rt = conversation("");
    rt.update(|shell, tx| shell.refuse(crate::notice::Refusal::CloseDm, tx));
    rt.frame(FRAME_S);
    holds_the_pointer(
        &mut rt,
        crate::notice::NOTICE_KEY,
        PressedKeyboard::StaysWhereItWas,
    );
    assert!(!offers_click(&rt, crate::notice::NOTICE_KEY));
}

#[test]
fn the_floating_call_video_holds_the_pointer() {
    let (mut rt, _inbox) = super::call_camera::with_camera(true);
    super::calls::open_hangout(&mut rt);
    // Person 2 shares their screen.
    super::call_camera::post(
        &mut rt,
        super::call_video_interest::call_view(7, false, &[2, 3], &[2, 3], &[2], &[], &[]),
    );
    // Elsewhere, the call floats over the conversation.
    click(
        &mut rt,
        &crate::channel_pane::channel_key(&super::composer::channel_id(1)),
    );
    holds_the_pointer(
        &mut rt,
        crate::shell::call_floating::FLOATING_VIDEO_KEY,
        PressedKeyboard::StaysWhereItWas,
    );
    assert!(!offers_click(
        &rt,
        crate::shell::call_floating::FLOATING_VIDEO_KEY
    ));
}

/// Whether assistive technology is offered a click on the element keyed `key`.
fn offers_click(rt: &Runtime<Shell>, key: &str) -> bool {
    fn find<'a>(node: &'a serde_json::Value, key: &str) -> Option<&'a serde_json::Value> {
        if node.get("key").and_then(serde_json::Value::as_str) == Some(key) {
            return Some(node);
        }
        match node {
            serde_json::Value::Array(items) => items.iter().find_map(|item| find(item, key)),
            serde_json::Value::Object(fields) => fields.values().find_map(|item| find(item, key)),
            _ => None,
        }
    }
    let tree = rt.accessibility_json();
    let node = find(&tree, key).expect("the surface is in the accessibility tree");
    node.get("actions")
        .and_then(serde_json::Value::as_array)
        .is_some_and(|actions| actions.iter().any(|action| action == "click"))
}

#[test]
fn quick_preview_holds_the_pointer_and_returns_focus_to_its_message() {
    use super::replying::{item, lia, message_id};
    use crate::timeline::{OpenTimeline, rows::message_part_key};
    use papo_sdk_ui::TimelineItem;
    use std::sync::Arc;

    let mut rt = conversation("");
    let clipboard = rune::clipboard::memory();
    rt.use_clipboard(&clipboard);
    let id = message_id(1);
    rt.update(|shell, _| {
        let open = shell.tabs.shown_mut().unwrap();
        let mut row = item(1, lia(), "", None);
        let Some(TimelineItem::Message { message, .. }) = Arc::get_mut(&mut row) else {
            panic!("expected message")
        };
        Arc::make_mut(message).embeds = Some(vec![papo_sdk::Embed {
            id: Some(papo_sdk::Uuid::from_u128(8).to_string()),
            url: Some("https://news.example/story".into()),
            kind: Some("post".into()),
            description: Some("line\n".repeat(12)),
            ..Default::default()
        }]);
        let mut timeline = OpenTimeline::loaded(open.key, vec![row].into());
        timeline.resources = open.resources.clone();
        *open = timeline;
    });
    for _ in 0..4 {
        rt.frame(FRAME_S);
    }
    let body = format!("media-{id}-0-card-body");
    assert!(rt.find(&body).is_some());
    assert!(rt.find(&format!("media-{id}-0-card-more")).is_some());
    let bounds = |rt: &Runtime<Shell>| {
        rt.elements()
            .into_iter()
            .find(|item| item.key.as_deref() == Some(body.as_str()))
            .unwrap()
            .rect
    };
    let rect = bounds(&rt);
    let (x, y) = rt.find(&body).unwrap();
    rt.pointer_move(x, y);
    rt.frame(FRAME_S);
    rt.pointer_down(x, y);
    rt.pointer_up(x, y);
    rt.frame(FRAME_S);
    assert!(
        rt.state.content.preview.is_some(),
        "body press was not handled at {x} {y}, hovered {:?}",
        pointed_at(&mut rt, (x, y))
    );
    for _ in 0..12 {
        rt.frame(FRAME_S);
    }
    assert!(rt.state.content.preview.is_some());
    assert!(
        rt.find("quick-preview-description").is_some(),
        "panel {:?} card {:?} conversation {:?} root {:?}",
        rt.find("quick-preview"),
        rt.find(&format!("media-{id}-0-card")),
        rt.find("conversation"),
        rt.find(super::super::view::ROOT_KEY)
    );
    holds_the_pointer(&mut rt, "quick-preview", PressedKeyboard::TakenBySurface);
    let (x, y) = empty_spot(&mut rt, "quick-preview");
    rt.wheel(x, y, 120.0);
    rt.frame(FRAME_S);
    assert!(rt.find("quick-preview").is_some());
    chord(&mut rt, 'a');
    chord(&mut rt, 'c');
    assert!(clipboard.text().is_some_and(|text| text.contains("line")));
    click(&mut rt, "quick-preview-copy-text");
    assert_eq!(
        clipboard.text().map(|text| text.to_string()),
        Some("line\n".repeat(12).trim().to_owned())
    );
    assert!(rt.find("quick-preview-copy").is_some());
    super::press(&mut rt, Key::Escape);
    for _ in 0..16 {
        rt.frame(FRAME_S);
    }
    assert!(rt.find("quick-preview").is_none());
    assert_eq!(focused(&rt), Some(message_part_key(id)));
    assert_eq!(bounds(&rt), rect);
    click(&mut rt, &body);
    rt.frame(FRAME_S);
    assert!(rt.find("quick-preview").is_some());
    rt.pointer_down(1.0, 1.0);
    rt.pointer_up(1.0, 1.0);
    for _ in 0..16 {
        rt.frame(FRAME_S);
    }
    rt.frame(FRAME_S);
    assert!(rt.find("quick-preview").is_none());
}
