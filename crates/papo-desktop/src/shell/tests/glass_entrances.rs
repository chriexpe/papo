//! Glass that arrives with what it belongs to: a call channel's stage and the header's pills land
//! whole with their conversation, and the composer's pill stays whole as an edit changes it; no
//! lens sits in a layer meanwhile. Glass faded inside a layer has no backdrop and draws solid,
//! the dark flash of a fading holder.

use rune::{Key, Runtime};

use super::calls::{open_hangout, with_room};
use super::replying::{conversation, focus_composer};
use super::{FRAME_S, Shell, press};

/// `rt`'s next `frames` frames: no glass in a layer on any of them, and `glass_at_least` lenses
/// once the first has drawn.
fn arrives_whole(rt: &mut Runtime<Shell>, frames: usize, glass_at_least: usize, what: &str) {
    for frame in 0..frames {
        let (glass, isolated, _) = crate::glass::tests::glass_isolation(rt);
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
    let before = crate::glass::tests::glass_isolation(&rt).0;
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
