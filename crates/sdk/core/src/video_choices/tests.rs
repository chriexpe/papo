//! The choices the editor offers for a video, against the SDK's own plan.

use super::*;
use crate::{AudioCoding, AudioFacts, FrameRate, ProbedContainer, VideoCoding, VideoFacts};
use std::sync::Arc;

/// Ten seconds of 1080p at 30 fps, 40 MB, a keyframe every two seconds.
fn facts(keyframes_us: &[u64]) -> MediaFacts {
    let mut facts = MediaFacts::new(ProbedContainer::Mp4, 10_000_000, 40 << 20);
    let mut video = VideoFacts::new(VideoCoding::H264, 1920, 1080);
    video.frame_rate = FrameRate::new(30, 1);
    facts.video = Some(video);
    facts.audio = vec![AudioFacts::new(AudioCoding::Aac, 2, 48_000)];
    facts.keyframes_us = Arc::from(keyframes_us);
    facts
}

fn choices(keyframes_us: &[u64], room_bytes: u64) -> VideoChoices {
    VideoChoices::new(
        facts(keyframes_us),
        ExportCapabilities::new(true, true),
        &AttachmentEdit::default(),
        room_bytes,
    )
}

fn range(start_us: u64, end_us: u64) -> TrimRange {
    TrimRange { start_us, end_us }
}

const GOP: [u64; 5] = [0, 2_000_000, 4_000_000, 6_000_000, 8_000_000];

#[test]
fn cut_exactly_is_offered_only_where_a_copy_cant_start_as_asked() {
    let video = choices(&GOP, 100 << 20);
    assert!(!video.offers_exact(Some(range(4_000_000, 9_000_000)), Anonymize::Off));
    assert!(video.offers_exact(Some(range(4_300_000, 9_000_000)), Anonymize::Off));
    // A source whose shown part starts past its first keyframe can't be copied from 0.
    let hidden = choices(&[1_800_000, 3_800_000], 100 << 20);
    assert!(hidden.offers_exact(Some(range(0, 3_000_000)), Anonymize::Off));
}

#[test]
fn picking_fit_again_keeps_the_resolution_agreed_to() {
    let mut video = choices(&GOP, 100 << 20);
    video.choose_size(SizeChoice::FitTo {
        max_bytes: 10 << 20,
    });
    video.allow_height = Some(720);
    video.choose_size(SizeChoice::FitTo {
        max_bytes: 10 << 20,
    });
    assert_eq!(video.allow_height, Some(720));
    video.choose_size(SizeChoice::FitTo {
        max_bytes: 25 << 20,
    });
    assert_eq!(video.allow_height, None, "another ceiling asks again");
}

#[test]
fn fit_is_held_to_the_room_and_not_offered_without_any() {
    let video = choices(&GOP, 30 << 20);
    assert_eq!(video.fit_choices(), [10 << 20, 25 << 20]);
    let mut tight = choices(&GOP, 3 << 20);
    assert_eq!(tight.fit_choices(), [3 << 20]);
    tight.choose_size(SizeChoice::FitTo {
        max_bytes: 10 << 20,
    });
    assert_eq!(tight.size_sent(), SizeChoice::FitTo { max_bytes: 3 << 20 });
    assert!(!choices(&GOP, 0).offers_fit());
}

#[test]
fn an_automatic_size_falls_back_to_the_cut_it_would_have_without() {
    let mut video = choices(&GOP, 100 << 20);
    video.choose_size(SizeChoice::Automatic {
        only_if_large: false,
        max_bytes: 100 << 20,
    });
    let off_keyframe = Some(range(4_300_000, 9_000_000));
    let plan = video.plan(off_keyframe, Anonymize::Off).unwrap();
    assert!(plan.compaction.is_some(), "picked by hand, it is tried");
    let cut = video.cut_plan(off_keyframe, Anonymize::Off).unwrap();
    assert_eq!(
        cut.expected.range.map(|kept| kept.start_us),
        Some(4_000_000)
    );
    assert!(video.offers_exact(off_keyframe, Anonymize::Off));
}

#[test]
fn a_lossless_cut_says_it_starts_on_the_keyframe_before() {
    let video = choices(&GOP, 100 << 20);
    let asked = range(4_300_000, 9_000_000);
    assert_eq!(
        video.cut_line(asked, Anonymize::Off),
        CutLine::Lossless {
            sent: range(4_000_000, 9_000_000),
            early: true,
        }
    );
    let mut exact = video.clone();
    exact.cut = TrimCut::Exact;
    assert_eq!(exact.cut_line(asked, Anonymize::Off), CutLine::Exact);
    let mut fitted = video;
    fitted.choose_size(SizeChoice::FitTo {
        max_bytes: 10 << 20,
    });
    assert_eq!(
        fitted.cut_line(asked, Anonymize::Off),
        CutLine::ExactWithSize
    );
}

#[test]
fn over_the_room_save_waits_and_the_caption_says_why() {
    // 40 MB over ten seconds, 30 MB left in the message: a copy of nine of them can't go.
    let video = choices(&GOP, 30 << 20);
    let most = Some(range(0, 9_000_000));
    assert!(matches!(
        video.outcome(most, Anonymize::Off),
        VideoOutcome::Over { expected_bytes, room_bytes: 31_457_280 }
            if expected_bytes > 30 << 20
    ));
    assert!(!video.plannable(most, Anonymize::Off));
    // Untouched it plans nothing, so it is shown as it is.
    assert_eq!(
        video.outcome(None, Anonymize::Off),
        VideoOutcome::AsItIs {
            original_bytes: 40 << 20
        }
    );
    // Untouched, with room, it goes as it is.
    let roomy = choices(&GOP, 100 << 20);
    assert_eq!(
        roomy.outcome(None, Anonymize::Off),
        VideoOutcome::AsItIs {
            original_bytes: 40 << 20
        }
    );
    assert!(roomy.plannable(None, Anonymize::Off));
}

#[test]
fn compact_videos_sizes_a_new_video_within_the_room() {
    let room = 30 << 20;
    assert_eq!(CompactVideos::Off.new_video_size(10 << 20, room), None);
    assert_eq!(
        CompactVideos::Smaller.new_video_size(10 << 20, room),
        Some(SizeChoice::Smaller { max_bytes: room })
    );
    assert_eq!(
        CompactVideos::KeepQuality.new_video_size(10 << 20, 200 << 20),
        Some(SizeChoice::Automatic {
            only_if_large: true,
            max_bytes: MAX_ATTACHMENT_BYTES,
        })
    );
    // Over the limit with almost no room: it waits for a trim or a size.
    assert_eq!(
        CompactVideos::Smaller.new_video_size(MAX_ATTACHMENT_BYTES + 1, 1 << 10),
        None
    );
}
