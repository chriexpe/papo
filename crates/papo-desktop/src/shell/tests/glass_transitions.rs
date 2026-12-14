//! Glass that comes and goes with what it belongs to: a call channel's stage and the header's
//! pills land whole with their conversation, and the composer's pill stays whole as an edit
//! changes it; the members sheet, the header's pills and the composer leave whole; no lens
//! sits in a layer meanwhile. Glass faded inside a layer has no backdrop and draws solid, the
//! dark flash of a fading holder.

use rune::{Key, Runtime};

use super::calls::{open_hangout, with_room};
use super::members_pane::with_members;
use super::navigation::{click, named};
use super::replying::{conversation, focus_composer};
use super::sidebar::general;
use super::update_notice::found;
use super::{FRAME_S, Shell, press};
use crate::glass::tests::{Painted, assert_fades, glass_isolation, painted};
use crate::members_pane::view::MEMBERS_SHEET_KEY;
use crate::rail::tile_key;
use crate::shell::header::ACTIONS_PILL_KEY;
use crate::shell::sidebar_view::OPENER_KEY;
use crate::shell::update_panel::UPDATE_PILL_KEY;

/// `rt`'s next `frames` frames: no glass in a layer on any of them, and `glass_at_least` lenses
/// once the first has drawn.
fn arrives_whole(rt: &mut Runtime<Shell>, frames: usize, glass_at_least: usize, what: &str) {
    for frame in 0..frames {
        let (glass, isolated, _) = glass_isolation(rt);
        assert!(
            glass >= glass_at_least,
            "{what}: its glass shows (frame {frame})"
        );
        assert_eq!(isolated, 0, "{what}: no glass in a layer on frame {frame}");
        rt.frame(FRAME_S);
    }
}

#[test]
fn the_composer_pill_stays_whole_when_an_edit_starts() {
    let mut rt = conversation("");
    focus_composer(&mut rt);
    for _ in 0..120 {
        rt.frame(FRAME_S);
    }
    rt.track_marks = true;
    // Up edits the last message: the pill takes the edit bar, and the squircles beside it go.
    press(&mut rt, Key::Up);
    arrives_whole(&mut rt, 30, 1, "the composer");
}

#[test]
fn a_call_channel_s_stage_arrives_whole() {
    let (mut rt, _inbox) = with_room(&[], &[]);
    rt.track_marks = true;
    let before = glass_isolation(&rt).0;
    open_hangout(&mut rt);
    arrives_whole(&mut rt, 30, before + 1, "the stage");
}

#[test]
fn the_header_pills_arrive_whole_with_their_conversation() {
    // The conversation has just opened: its header's pills are arriving.
    let mut rt = conversation("");
    rt.track_marks = true;
    rt.frame(FRAME_S);
    arrives_whole(&mut rt, 30, 2, "the header");
}

/// Glass that `leave` takes away with `key`: `rt` at rest first, its marks tracked; then no glass
/// in a layer on any frame while `key` leaves, and `key` gone after them. Returns those frames'
/// glass.
fn leaves_whole(
    rt: &mut Runtime<Shell>,
    key: &str,
    leave: impl FnOnce(&mut Runtime<Shell>),
    what: &str,
) -> Vec<Painted> {
    for _ in 0..120 {
        rt.frame(FRAME_S);
    }
    rt.track_marks = true;
    rt.frame(FRAME_S);
    assert!(rt.find(key).is_some(), "{what}: it shows first");
    assert!(glass_isolation(rt).0 > 0, "{what}: its glass shows first");
    leave(rt);
    let mut frames = Vec::new();
    for frame in 0..30 {
        let (_, isolated, _) = glass_isolation(rt);
        assert_eq!(isolated, 0, "{what}: no glass in a layer on frame {frame}");
        frames.push(painted(rt));
        rt.frame(FRAME_S);
    }
    assert!(rt.find(key).is_none(), "{what}: it is gone");
    frames
}

#[test]
fn the_members_sheet_leaves_whole() {
    let mut rt = with_members(3);
    rt.update(|shell, _tx| {
        shell.window_measured(crate::members_pane::WIDE_WINDOW_PT - 200.0);
    });
    click(&mut rt, crate::shell::header::MEMBERS_BUTTON_KEY);
    let frames = leaves_whole(
        &mut rt,
        MEMBERS_SHEET_KEY,
        |rt| press(rt, Key::Escape),
        "the members sheet",
    );
    // What leaves is the sheet itself: it fades out with its own lens.
    assert_fades(&frames, false, "the members sheet closing");
}

#[test]
fn the_header_s_right_pills_leave_whole_as_the_update_panel_opens() {
    let mut rt = conversation("");
    found(&mut rt, "2.0.1");
    // The panel takes the actions pill's place: the update pill and the actions pill go.
    leaves_whole(
        &mut rt,
        ACTIONS_PILL_KEY,
        |rt| click(rt, UPDATE_PILL_KEY),
        "the header's right pills",
    );
    // Ignored, the panel goes and the actions pill comes back.
    click(&mut rt, "update-ignore");
    arrives_whole(&mut rt, 30, 1, "the actions pill after Ignore");
    assert!(rt.find(ACTIONS_PILL_KEY).is_some());
}

#[test]
fn the_composer_leaves_whole_on_a_server_switch() {
    // Mirante shows no channel yet: nothing to write in.
    let mut rt = general(1000.0);
    leaves_whole(
        &mut rt,
        "composer-area",
        |rt| click(rt, &tile_key(named("Mirante"))),
        "the composer",
    );
}

#[test]
fn the_header_s_pills_leave_whole_when_no_conversation_shows() {
    // Folded, the sidebar's pill stays and leads the header alone; docked, the header goes.
    for width_pt in [600.0, 1000.0] {
        let mut rt = general(width_pt);
        leaves_whole(
            &mut rt,
            crate::shell::title::TITLE_PILL_KEY,
            |rt| {
                rt.update(|shell, tx| {
                    shell.select_direct(tx);
                    shell.tabs.show(None, false);
                });
                rt.frame(FRAME_S);
            },
            &format!("the header's pills at {width_pt} pt"),
        );
        assert_eq!(rt.find(OPENER_KEY).is_some(), width_pt < 700.0);
    }
}
