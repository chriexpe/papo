//! What a video's choices come to, over the boundary (`papo_sdk::video_choices::{CutLine,
//! VideoOutcome}`): how a trimmed video's cut lands, and what the plan says of the choices now.
//! The decisions are the SDK's; a client only words them.
use crate::{attachment_edit::FfiTrimRange, export_error::FfiExportRefusal};
use papo_sdk_ui::sdk::{
    self,
    video_choices::{CutLine, VideoOutcome},
};

/// How a trimmed video's cut lands.
#[derive(Clone, Copy, Debug, uniffi::Enum)]
pub enum FfiCutLine {
    /// Exact, in the same re-encode as the size.
    ExactWithSize,
    /// Re-encoded once to start exactly where asked.
    Exact,
    /// Copied without re-encoding, as `sent`; `early` when it starts on an earlier keyframe.
    Lossless {
        /// The part really sent.
        sent: FfiTrimRange,
        /// It starts before the asked start.
        early: bool,
    },
    /// A future SDK value that this binding cannot interpret.
    Unrecognized,
}

/// What the plan says of a video's choices now (`papo_sdk::video_choices::VideoOutcome`).
#[derive(Clone, Copy, Debug, uniffi::Enum)]
pub enum FfiVideoOutcome {
    /// More than the message has left, with nothing to bring it under: Save waits.
    Over {
        /// What it would weigh, in bytes.
        expected_bytes: u64,
        /// What the message has left, in bytes.
        room_bytes: u64,
    },
    /// Made smaller under `room_bytes`, at `frame_rate` first when the source runs above it.
    Smaller {
        /// The lower frame rate it goes to first, in millihertz (29 970 for 29.97 fps).
        frame_rate_millihertz: Option<u64>,
        /// The ceiling, in bytes.
        room_bytes: u64,
    },
    /// Compacted to fit `room_bytes` if it can, at its resolution and frame rate.
    CompactToFit {
        /// The ceiling, in bytes.
        room_bytes: u64,
    },
    /// Compacted to at most `bytes`, at its resolution and frame rate.
    Compact {
        /// At most this, in bytes.
        bytes: u64,
    },
    /// Not compacted: already efficient for its resolution.
    AlreadyEfficient,
    /// Not compacted: it can't be without changing it.
    CannotCompact,
    /// About `expected_bytes`, from `original_bytes`; at `lowered_to`p when agreed to.
    Estimate {
        /// What it is expected to weigh, in bytes.
        expected_bytes: u64,
        /// What the original weighs, in bytes.
        original_bytes: u64,
        /// The shorter side agreed to, in pixels.
        lowered_to: Option<u32>,
    },
    /// As it is.
    AsItIs {
        /// What the original weighs, in bytes.
        original_bytes: u64,
    },
    /// `max_bytes` is not enough at `from_short_side`p; `short_side`p fits once agreed to.
    NeedsLowerResolution {
        /// The ceiling, in bytes.
        max_bytes: u64,
        /// The source's shorter side, in pixels.
        from_short_side: u32,
        /// The shorter side that fits, in pixels.
        short_side: u32,
    },
    /// Why these choices can't be sent.
    Refused {
        /// The plan's refusal.
        reason: FfiExportRefusal,
    },
    /// A future SDK value that this binding cannot interpret.
    Unrecognized,
}

impl From<CutLine> for FfiCutLine {
    fn from(value: CutLine) -> Self {
        match value {
            CutLine::ExactWithSize => Self::ExactWithSize,
            CutLine::Exact => Self::Exact,
            CutLine::Lossless { sent, early } => Self::Lossless {
                sent: sent.into(),
                early,
            },
            _ => Self::Unrecognized,
        }
    }
}

impl From<VideoOutcome> for FfiVideoOutcome {
    fn from(value: VideoOutcome) -> Self {
        match value {
            VideoOutcome::Over {
                expected_bytes,
                room_bytes,
            } => Self::Over {
                expected_bytes,
                room_bytes,
            },
            VideoOutcome::Smaller {
                frame_rate,
                room_bytes,
            } => Self::Smaller {
                frame_rate_millihertz: frame_rate.map(sdk::FrameRate::millihertz),
                room_bytes,
            },
            VideoOutcome::CompactToFit { room_bytes } => Self::CompactToFit { room_bytes },
            VideoOutcome::Compact { bytes } => Self::Compact { bytes },
            VideoOutcome::AlreadyEfficient => Self::AlreadyEfficient,
            VideoOutcome::CannotCompact => Self::CannotCompact,
            VideoOutcome::Estimate {
                expected_bytes,
                original_bytes,
                lowered_to,
            } => Self::Estimate {
                expected_bytes,
                original_bytes,
                lowered_to,
            },
            VideoOutcome::AsItIs { original_bytes } => Self::AsItIs { original_bytes },
            VideoOutcome::NeedsLowerResolution {
                max_bytes,
                from_short_side,
                short_side,
            } => Self::NeedsLowerResolution {
                max_bytes,
                from_short_side,
                short_side,
            },
            VideoOutcome::Refused(reason) => Self::Refused {
                reason: reason.into(),
            },
            _ => Self::Unrecognized,
        }
    }
}
