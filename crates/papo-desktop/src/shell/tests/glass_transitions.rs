//! Glass that comes and goes with what it belongs to: a call channel's stage and the header's
//! pills land whole with their conversation, and the composer's pill stays whole as an edit
//! changes it; the members sheet, the header's pills (and the call pill as its call ends), the
//! composer (on a server switch and as a call's video hides the chat), the "Connected to" pill,
//! the viewer's saved pill and the stage leave whole; no lens sits in a layer meanwhile. Glass faded inside a layer has no backdrop and draws solid, the
//! dark flash of a fading holder.

use std::cell::Cell;
use std::rc::Rc;

use papo_sdk::{CallPhase, LocalAudio};
use rune::{Key, Runtime};

use super::call_camera::{call, post, with_camera};
use super::calls::{open_hangout, post_call, with_room, with_room_from};
use super::composer::channel_id;
use super::media::with_album;
use super::members_pane::with_members;
use super::navigation::{click, named};
use super::replying::{conversation, focus_composer, message_id};
use super::sidebar::general;
use super::update_notice::found;
use super::{FRAME_S, Shell, press};
use crate::call_pill::CALL_PILL_KEY;
use crate::call_stage::STAGE_KEY;
use crate::channel_pane::channel_key;
use crate::glass::tests::{Painted, assert_fades, glass_isolation, painted};
use crate::media_store::{MediaKey, MediaOf};
use crate::members_pane::view::MEMBERS_SHEET_KEY;
use crate::rail::tile_key;
use crate::shell::header::ACTIONS_PILL_KEY;
use crate::shell::sidebar_view::OPENER_KEY;
use crate::shell::title::TITLE_PILL_KEY;
use crate::shell::update_panel::UPDATE_PILL_KEY;
use crate::timeline::rows::message_key;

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

/// The members sheet, opened on a narrower window, closed by `close` (`how`): it leaves whole,
/// fading out with its own lens.
fn members_sheet_closes(how: &str, close: impl FnOnce(&mut Runtime<Shell>)) {
    let mut rt = with_members(3);
    rt.update(|shell, _tx| {
        shell.window_measured(crate::members_pane::WIDE_WINDOW_PT - 200.0);
    });
    click(&mut rt, crate::shell::header::MEMBERS_BUTTON_KEY);
    let what = format!("the members sheet closing on {how}");
    let frames = leaves_whole(&mut rt, MEMBERS_SHEET_KEY, close, &what);
    // What leaves is the sheet itself: it fades out with its own lens.
    assert_fades(&frames, false, &what);
}

#[test]
fn the_members_sheet_leaves_whole_on_escape() {
    members_sheet_closes("Escape", |rt| press(rt, Key::Escape));
}

#[test]
fn the_members_sheet_leaves_whole_on_a_press_outside() {
    // On the rows, left of the sheet.
    members_sheet_closes("a press outside", |rt| {
        rt.pointer_down(450.0, 300.0);
        rt.pointer_up(450.0, 300.0);
        rt.frame(FRAME_S);
    });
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
            TITLE_PILL_KEY,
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

#[test]
fn the_connected_pill_leaves_whole() {
    let mut rt = conversation("");
    rt.update(|shell, _tx| {
        if let crate::shell::Stage::Running { connected, .. } = &mut shell.stage {
            *connected = Some("Lumen".to_owned());
        }
    });
    let frames = leaves_whole(
        &mut rt,
        "connected",
        |rt| click(rt, "connected-dismiss"),
        "the connected pill",
    );
    // Its place stays: the pill fades out with its own lens.
    assert_fades(&frames, false, "the connected pill");
}

/// In hangout's video call (person 2's camera on), the stage shown.
fn in_video_call() -> Runtime<Shell> {
    let (mut rt, _inbox) = with_camera(true);
    open_hangout(&mut rt);
    post(&mut rt, call(7, true, true));
    rt
}

#[test]
fn the_composer_leaves_whole_as_the_chat_hides() {
    let mut rt = in_video_call();
    leaves_whole(
        &mut rt,
        crate::shell::view::FOOT_KEY,
        |rt| {
            rt.update(|shell, _tx| shell.call_chat_pressed());
            rt.frame(FRAME_S);
        },
        "the composer",
    );
}

#[test]
fn the_stage_leaves_whole_with_its_channel() {
    let mut rt = in_video_call();
    leaves_whole(
        &mut rt,
        STAGE_KEY,
        |rt| click(rt, &channel_key(&channel_id(1))),
        "the stage",
    );
}

/// The element keyed `key`, leaving or not: its effective opacity and its path.
fn drawn(rt: &Runtime<Shell>, key: &str) -> Option<(f32, String)> {
    rt.elements()
        .into_iter()
        .find(|element| element.key.as_deref() == Some(key))
        .map(|element| (element.opacity, element.path))
}

#[test]
fn the_call_pill_fades_out_alone_as_the_call_ends() {
    // Docked, #general shown: the title pill and the call pill share the header's left row.
    let (mut rt, _inbox) = with_room_from(conversation(""), &[2, 3], &[]);
    post_call(&mut rt, 7, CallPhase::Connected, LocalAudio::Live);
    for _ in 0..120 {
        rt.frame(FRAME_S);
    }
    rt.track_marks = true;
    rt.frame(FRAME_S);
    let title = drawn(&rt, TITLE_PILL_KEY).expect("the title pill");
    assert!(drawn(&rt, CALL_PILL_KEY).is_some(), "the call pill shows");
    rt.update(|shell, tx| {
        shell.client_call_posted(None, tx);
    });
    let mut fading = Vec::new();
    for frame in 0..30 {
        rt.frame(FRAME_S);
        assert_eq!(
            glass_isolation(&rt).1,
            0,
            "no glass in a layer on frame {frame}"
        );
        // The row stays: the title pill is never remounted, so it never fades in.
        assert_eq!(
            drawn(&rt, TITLE_PILL_KEY),
            Some(title.clone()),
            "frame {frame}"
        );
        fading.extend(drawn(&rt, CALL_PILL_KEY).map(|(opacity, _)| opacity));
    }
    // The call pill leaves alone, fading out (its own lens carries the fade).
    assert!(fading.len() > 2 && fading[0] < 1.0, "{fading:?}");
    assert!(
        fading.windows(2).all(|pair| pair[1] <= pair[0]),
        "{fading:?}"
    );
    assert!(drawn(&rt, CALL_PILL_KEY).is_none());
}

#[test]
fn the_viewer_s_saved_pill_leaves_by_its_lens() {
    let mut rt = with_album();
    rt.update(|_shell, tx| tx.focus(message_key(message_id(3)), true));
    rt.frame(FRAME_S);
    press(&mut rt, Key::Text("o".to_owned()));
    let serial = Rc::new(Cell::new(0));
    let saved = Rc::clone(&serial);
    rt.update(move |shell, _tx| {
        let key = MediaKey {
            account: shell.tabs.shown().unwrap().key.account,
            id: papo_sdk::Uuid::from_u128(0x9001),
            of: MediaOf::Attachment,
        };
        let started = shell.saves.started(key, || {}, true);
        let state = papo_sdk::SaveState::Saved(std::path::PathBuf::from("praia-1.jpg"));
        shell.saves.updated(key, started, &state, "praia-1.jpg");
        saved.set(shell.saves.pill().unwrap().serial);
    });
    assert!(rt.find(crate::viewer::view::VIEWER_KEY).is_some());
    let frames = leaves_whole(
        &mut rt,
        "saved-pill",
        move |rt| {
            rt.update(move |shell, _tx| {
                shell.saves.pill_gone(serial.get());
            });
            rt.frame(FRAME_S);
        },
        "the saved pill",
    );
    assert_fades(&frames, false, "the saved pill");
}

#[test]
fn the_pills_row_leaves_whole_over_a_stage() {
    use crate::shell::SettingChoice;
    use crate::voice_settings::{CallControls, LeavingShows};
    // The call's stage brought into #general, then no conversation shown: the header is the
    // call pill's row over the stage.
    let (mut rt, _inbox) = with_camera(true);
    rt.update(|shell, tx| {
        shell.settings_chosen(SettingChoice::LeavingCall(LeavingShows::Here), tx);
    });
    open_hangout(&mut rt);
    post(&mut rt, call(7, false, true));
    click(&mut rt, &channel_key(&channel_id(1)));
    rt.update(|shell, _tx| {
        shell.tabs.show(None, false);
    });
    rt.frame(FRAME_S);
    assert!(rt.find(STAGE_KEY).is_some(), "the stage shows");
    // The call's controls move above the account: the pill's row goes, the stage stays.
    leaves_whole(
        &mut rt,
        "header-pills",
        |rt| {
            rt.update(|shell, tx| {
                shell.settings_chosen(SettingChoice::CallControls(CallControls::AboveAccount), tx);
            });
            rt.frame(FRAME_S);
        },
        "the pills row",
    );
    assert!(rt.find(STAGE_KEY).is_some(), "the stage stays");
}
