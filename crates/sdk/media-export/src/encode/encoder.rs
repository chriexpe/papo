//! The H.264 encoder an encode uses, and its settings: x264 where it is linked, else Apple's
//! (`VideoToolbox`, in the iOS image).
//!
//! x264 takes the planner's rate control as it is. Apple's has neither a constant rate factor
//! nor a second pass: a size is one pass at the bitrate asked, which the SDK corrects when it
//! comes out large, and a quality is the bitrate that it takes for the picture, never above
//! what the source spends on it.

use crate::elements::{self, BranchError};
use gstreamer as gst;
use gstreamer::prelude::*;
use papo_sdk::video_plan::ordinary_bps;
use papo_sdk::{FrameRate, VideoCoding, VideoFacts, VideoRate};

/// x264's encoding threads: a phone keeps the rest for the interface (peak memory grows with
/// each, measured at about 390 MiB at 1080p with four).
const X264_THREADS: u32 = 4;

/// x264's lookahead, in frames: its default (40) doubles the frames held at 1080p.
const X264_LOOKAHEAD_FRAMES: i32 = 20;

/// The highest constant quality x264 takes (its `quantizer` range).
const X264_MOST_QUANTIZER: u32 = 50;

/// The highest bitrate the encoders take, in kilobits a second.
const MOST_KBPS: u32 = 2_048_000;

/// The rate factor at which a picture gets `ordinary_bps`; six less double it, as in x264.
const ORDINARY_CRF: f64 = 22.0;
const CRF_TO_DOUBLE: f64 = 6.0;

/// The longest time between two keyframes of Apple's encoder, which otherwise chooses it
/// itself: a player finds any moment soon.
const APPLE_KEYFRAMES_NS: u64 = 4_000_000_000;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum VideoEncoder {
    X264,
    Apple,
}

impl VideoEncoder {
    const ALL: [Self; 2] = [Self::X264, Self::Apple];

    /// The one to use here, if any.
    pub(super) fn available() -> Option<Self> {
        Self::ALL
            .into_iter()
            .find(|encoder| gst::ElementFactory::find(encoder.element()).is_some())
    }

    fn element(self) -> &'static str {
        match self {
            Self::X264 => "x264enc",
            Self::Apple => "vtenc_h264",
        }
    }

    /// How many times the source is read for `rate`.
    pub(super) fn passes(self, rate: VideoRate) -> u64 {
        match (self, rate) {
            (Self::X264, VideoRate::TwoPass { .. }) => 2,
            _ => 1,
        }
    }
}

/// What a video is encoded with.
pub(super) struct Encoding {
    pub(super) encoder: VideoEncoder,
    pub(super) rate: VideoRate,
    pub(super) source: VideoFacts,
    /// The coded size to encode at.
    pub(super) size: (u32, u32),
    /// The frames a second at most, when fewer than the source's are asked for.
    pub(super) frame_rate: Option<FrameRate>,
    /// x264's statistics base path, in scratch.
    pub(super) stats: String,
}

impl Encoding {
    /// The encoder for one pass; `analysis` is the first of two.
    pub(super) fn element(&self, analysis: bool) -> Result<gst::Element, BranchError> {
        let encoder = elements::make(self.encoder.element())?;
        match self.encoder {
            VideoEncoder::X264 => self.set_x264(&encoder, analysis)?,
            VideoEncoder::Apple => self.set_apple(&encoder)?,
        }
        Ok(encoder)
    }

    fn set_x264(&self, encoder: &gst::Element, analysis: bool) -> Result<(), BranchError> {
        encoder.set_property("threads", X264_THREADS);
        encoder.set_property("rc-lookahead", X264_LOOKAHEAD_FRAMES);
        encoder.set_property_from_str("speed-preset", "medium");
        match self.rate {
            VideoRate::TwoPass { bps } => {
                encoder.set_property("bitrate", kbps(bps));
                encoder.set_property_from_str("pass", if analysis { "pass1" } else { "pass2" });
                encoder.set_property("multipass-cache-file", &self.stats);
            }
            VideoRate::Quality { crf } => {
                encoder.set_property_from_str("pass", "qual");
                encoder.set_property("quantizer", u32::from(crf).min(X264_MOST_QUANTIZER));
            }
            _ => return Err(unknown_rate()),
        }
        Ok(())
    }

    fn set_apple(&self, encoder: &gst::Element) -> Result<(), BranchError> {
        let bps = match self.rate {
            VideoRate::TwoPass { bps } => bps,
            VideoRate::Quality { crf } => self.quality_bps(crf),
            _ => return Err(unknown_rate()),
        };
        encoder.set_property("bitrate", kbps(bps));
        encoder.set_property("realtime", false);
        // It refuses to start with B-frames where the frame rate is not known, as with a
        // phone's own recordings, whose frame rate varies.
        encoder.set_property("allow-frame-reordering", false);
        encoder.set_property("max-keyframe-interval-duration", APPLE_KEYFRAMES_NS);
        Ok(())
    }

    /// The bitrate standing for the constant rate factor `crf`.
    fn quality_bps(&self, crf: u8) -> u64 {
        let frame_rate = self.frame_rate.or(self.source.frame_rate);
        let steps = (ORDINARY_CRF - f64::from(crf)) / CRF_TO_DOUBLE;
        let wanted = scaled(ordinary_bps(self.size, frame_rate), steps.exp2());
        let Some(spent) = self.source.bitrate_bps else {
            return wanted;
        };
        // The same picture in H.264 takes more than in a newer codec, and a little more than
        // before in any: its earlier losses are encoded as if they belonged to it.
        let in_h264 = match self.source.codec {
            VideoCoding::Hevc | VideoCoding::Vp9 => 1.65,
            VideoCoding::Av1 => 2.2,
            _ => 1.1,
        };
        wanted.min(scaled(spent, in_h264))
    }
}

#[allow(
    clippy::cast_precision_loss,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    reason = "A bitrate is far below 2^52 and never negative."
)]
fn scaled(bps: u64, by: f64) -> u64 {
    (bps as f64 * by) as u64
}

fn kbps(bps: u64) -> u32 {
    u32::try_from(bps.div_ceil(1_000))
        .unwrap_or(u32::MAX)
        .clamp(1, MOST_KBPS)
}

fn unknown_rate() -> BranchError {
    BranchError::Unsupported("an unknown rate control")
}

#[cfg(test)]
mod tests {
    //! The passes and the bitrates that Apple's encoder is asked for.

    use super::*;

    fn quality(source: VideoFacts, size: (u32, u32), crf: u8) -> u64 {
        Encoding {
            encoder: VideoEncoder::Apple,
            rate: VideoRate::Quality { crf },
            source,
            size,
            frame_rate: None,
            stats: String::new(),
        }
        .quality_bps(crf)
    }

    fn recording(codec: VideoCoding, bps: Option<u64>) -> VideoFacts {
        let mut facts = VideoFacts::new(codec, 1920, 1080);
        facts.frame_rate = FrameRate::new(30, 1);
        facts.bitrate_bps = bps;
        facts
    }

    #[test]
    fn only_x264_reads_the_source_twice_for_a_size() {
        let size = VideoRate::TwoPass { bps: 1_000_000 };
        let quality = VideoRate::Quality { crf: 22 };
        assert_eq!(VideoEncoder::X264.passes(size), 2);
        assert_eq!(VideoEncoder::X264.passes(quality), 1);
        assert_eq!(VideoEncoder::Apple.passes(size), 1);
    }

    #[test]
    fn six_steps_of_quality_double_the_bitrate() {
        let source = recording(VideoCoding::H264, Some(60_000_000));
        let size = (1920, 1080);
        let ordinary = quality(source, size, 22);
        assert_eq!(ordinary, ordinary_bps(size, source.frame_rate));
        assert_eq!(quality(source, size, 16), ordinary * 2);
        assert_eq!(quality(source, size, 28), ordinary / 2);
        assert!(quality(source, (1280, 720), 22) < ordinary);
    }

    #[test]
    fn a_frugal_source_is_not_made_larger_than_its_picture_needs() {
        let size = (1920, 1080);
        let h264 = quality(recording(VideoCoding::H264, Some(2_000_000)), size, 18);
        assert_eq!(h264, 2_200_000);
        let hevc = quality(recording(VideoCoding::Hevc, Some(2_000_000)), size, 18);
        assert_eq!(hevc, 3_300_000);
        let unknown = quality(recording(VideoCoding::H264, None), size, 18);
        assert!(unknown > hevc);
    }
}
