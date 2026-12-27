//! Cuts decided on buffer times as a demuxer and a decoder push them.

use super::*;

const MS: u64 = 1_000_000;

fn window(end_ms: Option<u64>) -> Window {
    Window {
        keyframe_ns: 2_000 * MS,
        keyframe_dts_ns: 1_933 * MS,
        start_ns: 2_500 * MS,
        end_ns: end_ms.map(|end| end * MS),
    }
}

fn frame(pts_ms: u64, dts_ms: u64, keyframe: bool) -> Times {
    Times {
        pts_ns: pts_ms * MS,
        dts_ns: dts_ms * MS,
        duration_ns: 33 * MS,
        keyframe,
        before_segment: false,
    }
}

fn sample(pts_ms: u64) -> Times {
    Times {
        pts_ns: pts_ms * MS,
        dts_ns: pts_ms * MS,
        duration_ns: 21 * MS,
        keyframe: true,
        before_segment: false,
    }
}

#[test]
fn a_copy_starts_at_the_keyframe_and_ends_at_the_first_frame_shown_past_the_range() {
    let mut cut = Cut::copy(window(Some(4_000)), true);
    assert_eq!(
        cut.verdict(frame(1_000, 933, true)),
        Verdict::Drop,
        "an earlier keyframe"
    );
    assert_eq!(cut.verdict(frame(1_966, 1_900, false)), Verdict::Drop);
    assert_eq!(cut.verdict(frame(2_000, 1_933, true)), Verdict::Keep);
    assert_eq!(cut.verdict(frame(2_066, 1_966, false)), Verdict::Keep);
    assert_eq!(cut.verdict(frame(3_966, 3_900, false)), Verdict::Keep);
    assert_eq!(
        cut.verdict(frame(4_033, 3_933, false)),
        Verdict::End,
        "decoded before the end, shown after it"
    );
    assert_eq!(
        cut.verdict(frame(3_990, 3_966, false)),
        Verdict::End,
        "shown before the end, but it may need the frame left out"
    );
}

#[test]
fn a_copys_audio_follows_from_the_keyframes_decode_time() {
    let mut cut = Cut::copy(window(Some(4_000)), false);
    assert_eq!(cut.verdict(sample(1_920)), Verdict::Drop);
    assert_eq!(cut.verdict(sample(1_940)), Verdict::Keep);
    assert_eq!(cut.verdict(sample(4_000)), Verdict::End);
}

#[test]
fn a_first_keyframe_after_zero_still_starts_a_whole_copy() {
    let mut cut = Cut::copy(
        Window {
            keyframe_ns: 66 * MS,
            keyframe_dts_ns: 0,
            start_ns: 0,
            end_ns: None,
        },
        true,
    );
    assert_eq!(cut.verdict(frame(66, 0, true)), Verdict::Keep);
    assert_eq!(cut.verdict(frame(99_000, 98_900, false)), Verdict::Keep);
}

#[test]
fn an_encode_feeds_its_decoder_past_the_end_then_keeps_the_range_exactly() {
    let mut fed = Cut::feed(window(Some(4_000)), true);
    assert_eq!(fed.verdict(frame(1_966, 1_900, false)), Verdict::Drop);
    assert_eq!(fed.verdict(frame(2_000, 1_933, true)), Verdict::Keep);
    assert_eq!(
        fed.verdict(frame(4_500, 4_466, false)),
        Verdict::Keep,
        "inside the margin"
    );
    assert_eq!(fed.verdict(frame(5_100, 5_000, false)), Verdict::End);

    let mut kept = Cut::exact(window(Some(4_000)), true, 0);
    assert_eq!(kept.verdict(frame(2_466, 0, false)), Verdict::Drop);
    assert_eq!(kept.verdict(frame(2_500, 0, false)), Verdict::Keep);
    assert_eq!(kept.verdict(frame(3_966, 0, false)), Verdict::Keep);
    assert_eq!(kept.verdict(frame(4_000, 0, false)), Verdict::End);
}

#[test]
fn an_encodes_audio_feed_keeps_the_packet_across_the_start() {
    let mut fed = Cut::feed(window(None), false);
    assert_eq!(
        fed.verdict(sample(2_470)),
        Verdict::Drop,
        "ends before the start"
    );
    assert_eq!(fed.verdict(sample(2_490)), Verdict::Keep);
    assert_eq!(fed.verdict(sample(90_000)), Verdict::Keep, "no end");
}

#[test]
fn a_frame_cap_drops_frames_sooner_than_its_gap_and_never_two_in_a_row_at_twice_the_rate() {
    // 60 → 30: frames 16.7 ms apart, kept when 25 ms or more after the last kept.
    let mut kept = Cut::exact(
        Window {
            keyframe_ns: 0,
            keyframe_dts_ns: 0,
            start_ns: 0,
            end_ns: None,
        },
        true,
        25 * MS,
    );
    let verdicts: Vec<Verdict> = (0..6)
        .map(|index| kept.verdict(frame(index * 16_667 / 1_000, 0, false)))
        .collect();
    assert_eq!(
        verdicts,
        [
            Verdict::Keep,
            Verdict::Drop,
            Verdict::Keep,
            Verdict::Drop,
            Verdict::Keep,
            Verdict::Drop
        ]
    );
}

#[test]
fn exact_audio_keeps_the_buffers_across_its_edges_for_the_encoder_to_clip() {
    let mut kept = Cut::exact(window(Some(4_000)), false, 0);
    assert_eq!(kept.clipped_to(), Some((2_500 * MS, Some(4_000 * MS))));
    assert_eq!(
        kept.verdict(sample(2_470)),
        Verdict::Drop,
        "ends before the start"
    );
    assert_eq!(
        kept.verdict(sample(2_490)),
        Verdict::Keep,
        "across the start"
    );
    assert_eq!(kept.verdict(sample(3_990)), Verdict::Keep, "across the end");
    assert_eq!(kept.verdict(sample(4_000)), Verdict::End);
    assert_eq!(
        Cut::exact(window(None), true, 0).clipped_to(),
        None,
        "video is cut by frame"
    );
}

#[test]
fn hidden_frames_are_dropped_unless_a_decoder_needs_the_keyframe_before_the_first_shown() {
    let hidden = |keyframe| Times {
        before_segment: true,
        ..frame(0, 0, keyframe)
    };
    let late_first = Window {
        keyframe_ns: 500 * MS,
        keyframe_dts_ns: 466 * MS,
        start_ns: 0,
        end_ns: None,
    };
    let mut fed = Cut::feed(late_first, true);
    assert_eq!(fed.verdict(hidden(false)), Verdict::Drop);
    assert_eq!(fed.verdict(hidden(true)), Verdict::Keep);
    assert_eq!(
        fed.verdict(hidden(false)),
        Verdict::Keep,
        "the rest of its group"
    );
    assert_eq!(fed.verdict(frame(33, 0, false)), Verdict::Keep);
    let mut copied = Cut::copy(late_first, true);
    assert_eq!(
        copied.verdict(hidden(true)),
        Verdict::Drop,
        "a copy never carries hidden frames"
    );
    let mut fed_later = Cut::feed(window(None), true);
    assert_eq!(
        fed_later.verdict(hidden(true)),
        Verdict::Drop,
        "its own keyframe is shown"
    );
}

#[test]
fn a_drained_stream_ends_once_the_range_is_well_past() {
    let mut drained = Cut::drained(window(Some(4_000)));
    assert_eq!(drained.verdict(sample(100)), Verdict::Drop);
    assert_eq!(drained.verdict(sample(5_100)), Verdict::End);
}
