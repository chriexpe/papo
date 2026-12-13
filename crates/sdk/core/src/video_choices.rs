//! A video's choices in an editor (`docs` §14.10, the video editor): how its trim cuts (on a
//! keyframe, or exactly), its size (Original, an automatic compaction, or Fit to size with the
//! ceiling chosen and the resolution agreed to) held to what the message has left, its frame
//! rate, and what the SDK's plan says of them now: the part really sent, about how large, or why
//! it can't be. Also the size Compact videos gives a newly attached video.
//!
//! Owns these rules for every client's editor; the plan is `video_plan`'s, the same one Save's
//! preparation runs, so what an editor shows is what is sent. Drawing, playing and the timeline's
//! handles are the clients' (the handles on [`VideoChoices::grid`], through `trim_selection`).

mod outcome;

pub use outcome::{CutLine, VideoOutcome};

use crate::video_plan::{self, ExportPlan, ExportRefusal};

use crate::{
    Anonymize, AttachmentEdit, ExportCapabilities, FrameRate, FrameRateChoice,
    MAX_ATTACHMENT_BYTES, MediaFacts, SizeChoice, TrimCut, TrimGrid, TrimRange,
};

/// The ceilings Fit to size offers, in bytes: 10, 25, 50 and 100 MB (binary, as shown).
pub const FIT_CHOICES: [u64; 4] = [10 << 20, 25 << 20, 50 << 20, 100 << 20];

/// A frame's length when the video states no rate, in microseconds (30 frames a second).
const DEFAULT_FRAME_US: u64 = 33_333;

/// One video's choices while the editor is open.
#[derive(Clone, Debug, PartialEq)]
pub struct VideoChoices {
    /// What the probe read of the video.
    pub facts: MediaFacts,
    /// What this device's exporter can do.
    pub capabilities: ExportCapabilities,
    /// "Cut exactly here".
    pub cut: TrimCut,
    /// Original, or Fit to size with the ceiling chosen (before the message's room).
    pub size: SizeChoice,
    /// The shorter side agreed to, when a size needs a lower one.
    pub allow_height: Option<u32>,
    /// What the message has left for this file, in bytes.
    pub room_bytes: u64,
    /// Fit to size's frame rate: the source's, or at most 30.
    pub frame_rate: FrameRateChoice,
}

impl VideoChoices {
    /// The choices a tile's `edit` holds, for a video of `facts`, with `room_bytes` left in its
    /// message.
    #[must_use]
    pub fn new(
        facts: MediaFacts,
        capabilities: ExportCapabilities,
        edit: &AttachmentEdit,
        room_bytes: u64,
    ) -> Self {
        Self {
            facts,
            capabilities,
            cut: edit.cut,
            size: edit.size,
            allow_height: edit.allow_height,
            room_bytes: room_bytes.min(MAX_ATTACHMENT_BYTES),
            frame_rate: edit.frame_rate,
        }
    }

    /// The grid the handles snap to: one frame, at the video's average rate.
    #[must_use]
    pub fn grid(&self) -> Option<TrimGrid> {
        let frame_us = self
            .facts
            .video
            .and_then(|video| video.frame_rate)
            .map_or(DEFAULT_FRAME_US, |rate| {
                1_000_000 * u64::from(rate.denominator) / u64::from(rate.numerator)
            })
            .clamp(1_000, 1_000_000);
        TrimGrid::new(
            1_000_000,
            self.facts.duration_us,
            u32::try_from(frame_us).unwrap_or(33_333),
            0,
        )
    }

    /// Whether Size is offered: only where this device can re-encode.
    #[must_use]
    pub fn offers_size(&self) -> bool {
        self.capabilities.encode
    }

    /// The ceilings Fit offers: the standard ones up to what the message has left, or just that
    /// when it is less than the smallest.
    #[must_use]
    pub fn fit_choices(&self) -> Vec<u64> {
        let fitting: Vec<u64> = FIT_CHOICES
            .iter()
            .copied()
            .filter(|bytes| *bytes <= self.room_bytes)
            .collect();
        if fitting.is_empty() && self.room_bytes > 0 {
            vec![self.room_bytes]
        } else {
            fitting
        }
    }

    /// Fit to size with `max_bytes`, or Original.
    pub fn choose_size(&mut self, size: SizeChoice) {
        if self.size == size {
            return;
        }
        self.size = size;
        // A ceiling changed: an earlier consent to a resolution is for another size.
        self.allow_height = None;
    }

    /// Whether Fit to size can be offered: this device re-encodes and the message has room.
    #[must_use]
    pub fn offers_fit(&self) -> bool {
        self.offers_size() && self.room_bytes > 0
    }

    /// The size Save sends: Fit's ceiling held to what the message has left, an automatic
    /// size given it.
    #[must_use]
    pub fn size_sent(&self) -> SizeChoice {
        match self.size {
            SizeChoice::FitTo { max_bytes } => SizeChoice::FitTo {
                max_bytes: max_bytes.min(self.room_bytes),
            },
            SizeChoice::Automatic { only_if_large, .. } => SizeChoice::Automatic {
                only_if_large,
                max_bytes: self.room_bytes,
            },
            SizeChoice::Smaller { .. } => SizeChoice::Smaller {
                max_bytes: self.room_bytes,
            },
            other => other,
        }
    }

    /// The frame rate Save sends: Fit's choice; an automatic size or Original keep the
    /// source's (a smaller file lowers it itself).
    #[must_use]
    pub fn frame_rate_sent(&self) -> FrameRateChoice {
        match self.size {
            SizeChoice::FitTo { .. } => self.frame_rate,
            _ => FrameRateChoice::Source,
        }
    }

    /// The lower frame rate Fit can offer for this video ("At most 30 fps"), when it is above.
    #[must_use]
    pub fn lower_frame_rate(&self) -> Option<FrameRate> {
        video_plan::frame_rate_cap(&self.facts).map(|cap| cap.rate)
    }

    /// The edit these choices make with `trim` and `anonymize`, the ceiling held to the room.
    #[must_use]
    pub fn edit(&self, trim: Option<TrimRange>, anonymize: Anonymize) -> AttachmentEdit {
        AttachmentEdit {
            anonymize,
            trim,
            cut: self.cut,
            size: self.size_sent(),
            allow_height: self.allow_height,
            frame_rate: self.frame_rate_sent(),
            ..AttachmentEdit::default()
        }
    }

    /// The SDK's plan for `trim` now.
    ///
    /// # Errors
    /// Why the plan refuses these choices.
    pub fn plan(
        &self,
        trim: Option<TrimRange>,
        anonymize: Anonymize,
    ) -> Result<ExportPlan, ExportRefusal> {
        video_plan::plan(&self.facts, &self.edit(trim, anonymize), self.capabilities)
    }

    /// The SDK's plan for `trim` without a size: where the cut lands as it is, which an
    /// automatic size falls back to when compacting isn't kept.
    ///
    /// # Errors
    /// Why the plan refuses the cut.
    pub fn cut_plan(
        &self,
        trim: Option<TrimRange>,
        anonymize: Anonymize,
    ) -> Result<ExportPlan, ExportRefusal> {
        let as_it_is = AttachmentEdit {
            size: SizeChoice::Original,
            ..self.edit(trim, anonymize)
        };
        video_plan::plan(&self.facts, &as_it_is, self.capabilities)
    }

    /// Whether "Cut exactly here" is offered for `trim`: chosen already, or this device
    /// re-encodes and a lossless cut can't start where asked (it starts on an earlier keyframe,
    /// or the source can't be copied at all).
    #[must_use]
    pub fn offers_exact(&self, trim: Option<TrimRange>, anonymize: Anonymize) -> bool {
        if self.cut == TrimCut::Exact {
            return true;
        }
        if !self.capabilities.encode || trim.is_none() {
            return false;
        }
        match self.cut_plan(trim, anonymize) {
            Ok(plan) => {
                plan.expected.range.map(|range| range.start_us) != trim.map(|range| range.start_us)
            }
            Err(refusal) => refusal == ExportRefusal::CannotCopy,
        }
    }
}

/// The least room an oversized video is prepared to fit into on its own, in bytes: under it a fit
/// would only fail, so it waits for the sender's trim or size.
pub const MIN_FIT_ROOM_BYTES: u64 = 1 << 20;

/// What an attached video carries by default (Compact videos, a device setting).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[non_exhaustive]
pub enum CompactVideos {
    /// Sent as it is.
    #[default]
    Off,
    /// Compacted at its own resolution and frame rate, when large and worth it.
    KeepQuality,
    /// Made smaller: frame rate first, then quality and resolution.
    Smaller,
}

impl CompactVideos {
    /// The size it gives a video, `max_bytes` being what a message can hold; `None` for Off.
    /// Keep quality's is the standing one: tried only on videos large for what they show, or
    /// over `max_bytes`.
    #[must_use]
    pub const fn size(self, max_bytes: u64) -> Option<SizeChoice> {
        match self {
            Self::Off => None,
            Self::KeepQuality => Some(SizeChoice::Automatic {
                only_if_large: true,
                max_bytes,
            }),
            Self::Smaller => Some(SizeChoice::Smaller { max_bytes }),
        }
    }

    /// The size a newly attached video of `size_bytes` starts with, `room_bytes` being what its
    /// message has left: this level's, held to the room and the attachment limit. One over the
    /// limit with less room than [`MIN_FIT_ROOM_BYTES`] gets none (it waits for a trim or a
    /// size). `None` keeps it as it is.
    #[must_use]
    pub fn new_video_size(self, size_bytes: u64, room_bytes: u64) -> Option<SizeChoice> {
        let room = room_bytes.min(MAX_ATTACHMENT_BYTES);
        let oversized = size_bytes > MAX_ATTACHMENT_BYTES;
        if oversized && room < MIN_FIT_ROOM_BYTES {
            return None;
        }
        self.size(room)
    }
}

#[cfg(test)]
mod tests;
