//! The output checks on facts and packet lists shaped as an exporter reads them.

use super::*;
use crate::{
    AudioCoding, AudioFacts, FrameCap, FrameRate, ProbedContainer, VideoCoding, VideoFacts,
    VideoRate,
};

fn facts(duration_us: u64, audio: usize) -> MediaFacts {
    let mut facts = MediaFacts::new(ProbedContainer::Mp4, duration_us, 1);
    facts.video = Some(VideoFacts::new(VideoCoding::H264, 64, 48));
    facts.audio = vec![AudioFacts::new(AudioCoding::Aac, 2, 48_000); audio];
    facts
}

fn video(pts_us: i64) -> ShownPacket {
    ShownPacket::new(true, pts_us, false)
}

fn audio(pts_us: i64) -> ShownPacket {
    ShownPacket::new(false, pts_us, false)
}

#[test]
fn an_output_of_the_range_with_every_stream_passes() {
    let range = TrimRange {
        start_us: 3_096_100,
        end_us: 9_000_000,
    };
    assert_eq!(
        compare(&facts(17_000_000, 2), &facts(5_953_022, 2), Some(range)),
        Ok(())
    );
    assert_eq!(
        compare(&facts(17_000_000, 2), &facts(8_000_000, 2), Some(range)),
        Err(Mismatch::Length)
    );
    assert_eq!(
        compare(&facts(17_000_000, 2), &facts(5_900_000, 1), Some(range)),
        Err(Mismatch::Streams),
        "an audio stream dropped"
    );
}

#[test]
fn hidden_packets_or_a_late_first_frame_fail() {
    let slack = Slack::for_source(&facts(1_000_000, 1));
    let stored = [video(0), video(33_000), audio(0), audio(21_000)];
    assert_eq!(hidden(&stored, stored.len(), slack), Ok(0));
    let leading = [video(72_786), audio(0)];
    assert_eq!(
        hidden(&leading, 2, slack),
        Ok(72_786),
        "a copy's audio lead"
    );
    let shown = [video(33_000), audio(0), audio(21_000)];
    assert_eq!(hidden(&shown, 4, slack), Err(Mismatch::Hidden));
    let late = [video(1_500_000), audio(0)];
    assert_eq!(hidden(&late, 2, slack), Err(Mismatch::LateStart));
}

#[test]
fn a_discarded_frame_fails_but_an_encoders_audio_priming_passes() {
    let slack = Slack::for_source(&facts(1_000_000, 1));
    // AAC's priming packet, as every encode writes it.
    let primed = [ShownPacket::new(false, -21_333, true), video(0), audio(0)];
    assert_eq!(hidden(&primed, 3, slack), Ok(0));
    // A pre-roll an edit list hides, counted alike either way.
    let preroll = [ShownPacket::new(true, -200_000, true), video(0), audio(0)];
    assert_eq!(hidden(&preroll, 3, slack), Err(Mismatch::Discarded));
    let early_audio = [ShownPacket::new(false, -500_000, true), video(0), audio(0)];
    assert_eq!(hidden(&early_audio, 3, slack), Err(Mismatch::Discarded));
}

#[test]
fn an_encode_over_its_frame_cap_or_at_another_size_fails() {
    let mut output = facts(4_000_000, 1);
    if let Some(video) = output.video.as_mut() {
        (video.display_width, video.display_height) = (1920, 1080);
        video.frame_rate = FrameRate::new(60, 1);
    }
    let cap = FrameCap::new(FrameRate::new(60, 2).unwrap(), 25_000);
    let settings =
        |side| EncodeSettings::new(VideoRate::Quality { crf: 24 }, side, 128_000).at_most(cap);
    assert_eq!(planned(&output, &settings(None)), Err(Mismatch::FrameRate));
    if let Some(video) = output.video.as_mut() {
        video.frame_rate = FrameRate::new(30, 1);
    }
    assert_eq!(planned(&output, &settings(Some(1080))), Ok(()));
    assert_eq!(planned(&output, &settings(Some(720))), Err(Mismatch::Size));
}

#[test]
fn a_short_capped_clip_may_average_one_frame_high() {
    // Half a second of 60 → 30: 15 frames, the last keeping 1/60 s, read as 31.03.
    let mut output = facts(483_333, 1);
    if let Some(video) = output.video.as_mut() {
        video.frame_rate = FrameRate::new(900, 29);
    }
    let cap = FrameCap::new(FrameRate::new(60, 2).unwrap(), 25_000);
    let settings = EncodeSettings::new(VideoRate::Quality { crf: 24 }, None, 128_000).at_most(cap);
    assert_eq!(planned(&output, &settings), Ok(()));
}

#[test]
fn slack_grows_with_a_low_frame_rate() {
    let mut ten_fps = facts(4_000_000, 1);
    if let Some(video) = ten_fps.video.as_mut() {
        video.frame_rate = FrameRate::new(10, 1);
    }
    let range = TrimRange {
        start_us: 0,
        end_us: 4_000_000,
    };
    // A 10 fps copy with three B-frames, as measured: 4.508 s, first frame at 208 ms.
    assert_eq!(compare(&ten_fps, &facts(4_508_000, 1), Some(range)), Ok(()));
    let slack = Slack::for_source(&ten_fps);
    let listing = [video(208_000), audio(0)];
    assert_eq!(hidden(&listing, 2, slack), Ok(208_000));
    assert_eq!(
        compare(&facts(4_000_000, 1), &facts(4_508_000, 1), Some(range)),
        Err(Mismatch::Length),
        "without a frame rate the floor holds"
    );
}
