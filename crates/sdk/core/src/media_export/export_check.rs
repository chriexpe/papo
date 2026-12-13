//! The check every exporter runs on its output before handing it to the SDK, which then
//! verifies its structure and, when anonymized, its keep-list. The output must hold what was
//! asked: as long as the range, with video and every audio stream the source had. No edit list
//! may hide frames or samples outside the range: the packets a player shows are every packet
//! the file holds. An encode must hold to its frame cap and size.
//!
//! Owns the rules and their slack. Reading an output's facts and packets is the exporter's own
//! tool work, as is decoding its first seconds.

use super::{EncodeSettings, MediaFacts};
use crate::TrimRange;

/// How far an output's length may stray from the range asked, in microseconds, at least: a copy
/// keeps whole frames and audio packets at both ends.
const LENGTH_SLACK_US: u64 = 400_000;

/// A copy's first video frame may come this late, in microseconds, at least (its B-frame delay).
const FIRST_FRAME_SLACK_US: u64 = 200_000;

/// How many frames a copy's ends may stray by: a reorder delay of up to four frames at each.
const SLACK_FRAMES: u64 = 4;

/// How far below zero a video packet's time may read from rounding alone, in microseconds.
const NEGATIVE_ROUNDING_US: i64 = 500;

/// How far before zero an audio stream's priming may start, in microseconds: one AAC frame
/// (1024 samples) down to about 10 kHz.
const AUDIO_PRIMING_US: i64 = 100_000;

/// How far over its cap an output's average frame rate may read, in thousandths: a capped
/// variable-rate recording averages at or under it, and rounding adds a little.
const FRAME_RATE_SLACK_PERMILLE: u64 = 1_030;

/// How far a scaled side may be from the one asked, in pixels: kept even for 4:2:0.
const SIDE_SLACK_PX: u32 = 2;

/// The slack an output's length and first frame get: the floors above, or four
/// frames of the source (a 10 fps screen recording's B-frames delay it 400 ms).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Slack {
    length_us: u64,
    first_frame_us: u64,
}

impl Slack {
    /// The slack for a source with these facts.
    #[must_use]
    pub fn for_source(source: &MediaFacts) -> Self {
        let frames_us = source
            .video
            .as_ref()
            .and_then(|video| video.frame_rate)
            .map_or(0, |rate| {
                (u64::from(rate.denominator) * 1_000_000 * SLACK_FRAMES)
                    / u64::from(rate.numerator.max(1))
            });
        Self {
            length_us: LENGTH_SLACK_US.max(frames_us.saturating_mul(2)),
            first_frame_us: FIRST_FRAME_SLACK_US.max(frames_us),
        }
    }
}

/// Why an output failed its check.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum Mismatch {
    /// Its length is not the range's.
    Length,
    /// A video or audio stream of the source is missing.
    Streams,
    /// An edit list hides whole packets.
    Hidden,
    /// Its first video frame is not at its start.
    LateStart,
    /// A packet is discarded by an edit list, or comes before the start: a player hides it.
    Discarded,
    /// More frames a second than the encode was held to.
    FrameRate,
    /// Not the shorter side the encode scaled to.
    Size,
}

/// One packet of the output, as a player shows it (edit lists applied).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub struct ShownPacket {
    /// It belongs to the video stream; otherwise to an audio stream.
    pub video: bool,
    /// Its presentation time, in microseconds from the output's start; negative before it.
    pub pts_us: i64,
    /// An edit list marks it discarded.
    pub discarded: bool,
}

impl ShownPacket {
    /// A packet as stated.
    #[must_use]
    pub const fn new(video: bool, pts_us: i64, discarded: bool) -> Self {
        Self {
            video,
            pts_us,
            discarded,
        }
    }
}

/// The output's facts against the source's and the range asked.
///
/// # Errors
/// [`Mismatch::Length`] or [`Mismatch::Streams`].
pub fn compare(
    source: &MediaFacts,
    output: &MediaFacts,
    range: Option<TrimRange>,
) -> Result<(), Mismatch> {
    let wanted = range.map_or(source.duration_us, |range| {
        range.end_us.saturating_sub(range.start_us)
    });
    if output.duration_us.abs_diff(wanted) > Slack::for_source(source).length_us {
        return Err(Mismatch::Length);
    }
    if source.video.is_some() != output.video.is_some() || output.audio.len() != source.audio.len()
    {
        return Err(Mismatch::Streams);
    }
    Ok(())
}

/// One frame over the output's length, in millihertz × 1000: an MP4's last frame keeps the
/// source's interval, so a short capped clip averages a frame high (0.5 s of 60 → 30 reads 31).
fn one_frame_millihertz(output: &MediaFacts) -> u64 {
    1_000_000_000_000 / output.duration_us.max(1)
}

/// A re-encode's output against what it was asked for: its frame rate at most the cap, and its
/// shorter side the one scaled to.
///
/// # Errors
/// [`Mismatch::Streams`] without video, [`Mismatch::FrameRate`] or [`Mismatch::Size`].
pub fn planned(output: &MediaFacts, settings: &EncodeSettings) -> Result<(), Mismatch> {
    let Some(video) = output.video.as_ref() else {
        return Err(Mismatch::Streams);
    };
    if let (Some(cap), Some(rate)) = (settings.frame_rate, video.frame_rate)
        && rate.millihertz() * 1_000
            > cap.rate.millihertz() * FRAME_RATE_SLACK_PERMILLE + one_frame_millihertz(output)
    {
        return Err(Mismatch::FrameRate);
    }
    if let Some(side) = settings.short_side
        && video.short_side().abs_diff(side) > SIDE_SLACK_PX
    {
        return Err(Mismatch::Size);
    }
    Ok(())
}

/// The packets a player shows against the count the file stores: nothing is hidden when the
/// counts match, no packet is discarded or comes before the start, and the first video frame
/// comes within `slack`. Returns how long the output's first packet comes before its first video
/// frame (a copy's audio lead), in microseconds.
///
/// # Errors
/// [`Mismatch::Hidden`], [`Mismatch::Discarded`] or [`Mismatch::LateStart`].
pub fn hidden(shown: &[ShownPacket], stored: usize, slack: Slack) -> Result<u64, Mismatch> {
    if shown.len() != stored {
        return Err(Mismatch::Hidden);
    }
    let mut first_video: Option<u64> = None;
    let mut first_any: Option<u64> = None;
    for packet in shown {
        // Hidden: a video frame discarded or before zero (beyond rounding); audio further
        // before zero than an encoder's priming (AAC's first packet sits at -21 ms, discarded).
        let hidden = if packet.video {
            packet.discarded || packet.pts_us < -NEGATIVE_ROUNDING_US
        } else {
            (packet.discarded || packet.pts_us < 0) && packet.pts_us < -AUDIO_PRIMING_US
        };
        if hidden {
            return Err(Mismatch::Discarded);
        }
        let at = packet.pts_us.max(0).unsigned_abs();
        first_any = Some(first_any.map_or(at, |first| first.min(at)));
        if packet.video {
            first_video = Some(first_video.map_or(at, |first| first.min(at)));
        }
    }
    if first_video.is_some_and(|first| first > slack.first_frame_us) {
        return Err(Mismatch::LateStart);
    }
    Ok(match (first_video, first_any) {
        (Some(video), Some(any)) => video.saturating_sub(any),
        _ => 0,
    })
}

#[cfg(test)]
mod tests;
