//! What a video's choices come to, for the lines an editor shows under them: how a trimmed
//! video's cut lands, and what the plan expects (or why it can't), with whether Save can take
//! them. Decided here from the SDK's plan; the words are the clients'.

use super::VideoChoices;
use crate::video_plan::{self, ExportPlan, ExportRefusal};
use crate::{Anonymize, FrameRate, SizeChoice, TrimCut, TrimRange};

/// How a trimmed video's cut lands, for the line under its timeline.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum CutLine {
    /// A size re-encodes whatever cut it carries, so the cut is exact in that same re-encode.
    ExactWithSize,
    /// Re-encoded once to start exactly where asked.
    Exact,
    /// Copied without re-encoding, as `sent`; `early` when it starts on the keyframe before
    /// the asked start.
    Lossless {
        /// The part really sent.
        sent: TrimRange,
        /// It starts before the asked start.
        early: bool,
    },
}

/// What the plan says of a video's choices now, for the caption under them.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum VideoOutcome {
    /// About `expected_bytes`: more than the `room_bytes` its message has left, with nothing
    /// that would bring it under. Save waits for a trim or a size.
    Over {
        /// What it would weigh.
        expected_bytes: u64,
        /// What the message has left.
        room_bytes: u64,
    },
    /// Made smaller under `room_bytes`, at `frame_rate` first when it runs above it.
    Smaller {
        /// The lower frame rate it is sent at first, when the source runs above 30.
        frame_rate: Option<FrameRate>,
        /// The ceiling.
        room_bytes: u64,
    },
    /// Compacted to fit `room_bytes` if it can, at its resolution and frame rate.
    CompactToFit {
        /// The ceiling.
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
    /// About `expected_bytes`, from `original_bytes`; sent at `lowered_to`p when agreed to.
    Estimate {
        /// What it is expected to weigh.
        expected_bytes: u64,
        /// What the original weighs.
        original_bytes: u64,
        /// The shorter side agreed to, when lowered.
        lowered_to: Option<u32>,
    },
    /// `original_bytes`, as it is.
    AsItIs {
        /// What the original weighs.
        original_bytes: u64,
    },
    /// `max_bytes` is not enough for `from_short_side`p at this length: offered at
    /// `short_side`p, once agreed to.
    NeedsLowerResolution {
        /// The ceiling.
        max_bytes: u64,
        /// The source's shorter side.
        from_short_side: u32,
        /// The shorter side that fits.
        short_side: u32,
    },
    /// Why these choices can't be sent.
    Refused(ExportRefusal),
}

impl VideoChoices {
    /// How `trim` (kept as `kept`) lands: on a keyframe or exactly. Only for a trimmed video.
    #[must_use]
    pub fn cut_line(&self, trim: TrimRange, anonymize: Anonymize) -> CutLine {
        if matches!(self.size, SizeChoice::FitTo { .. }) {
            return CutLine::ExactWithSize;
        }
        // An automatic size's cut is the one it falls back to.
        let plan = if matches!(self.size, SizeChoice::Automatic { .. }) {
            self.cut_plan(Some(trim), anonymize)
        } else {
            self.plan(Some(trim), anonymize)
        };
        let reencodes = plan.as_ref().is_ok_and(|plan| plan.expected.reencodes);
        if reencodes || self.cut == TrimCut::Exact {
            return CutLine::Exact;
        }
        let sent = plan
            .ok()
            .and_then(|plan| plan.expected.range)
            .unwrap_or(trim);
        CutLine::Lossless {
            sent,
            early: sent.start_us < trim.start_us,
        }
    }

    /// What the plan says of these choices with `trim` now.
    #[must_use]
    pub fn outcome(&self, trim: Option<TrimRange>, anonymize: Anonymize) -> VideoOutcome {
        let original_bytes = self.facts.size_bytes;
        let changed = trim.is_some() || matches!(self.size, SizeChoice::FitTo { .. });
        match self.plan(trim, anonymize) {
            Ok(plan) if plan.compaction.is_none() && plan.expected.bytes > self.room_bytes => {
                VideoOutcome::Over {
                    expected_bytes: plan.expected.bytes,
                    room_bytes: self.room_bytes,
                }
            }
            Ok(plan)
                if matches!(
                    self.size,
                    SizeChoice::Automatic { .. } | SizeChoice::Smaller { .. }
                ) =>
            {
                self.compaction_outcome(&plan, trim)
            }
            Ok(plan) if changed => VideoOutcome::Estimate {
                expected_bytes: plan.expected.bytes,
                original_bytes,
                lowered_to: plan
                    .expected
                    .short_side
                    .filter(|_| self.allow_height.is_some()),
            },
            Ok(_) | Err(ExportRefusal::NothingToDo) => VideoOutcome::AsItIs { original_bytes },
            Err(ExportRefusal::NeedsLowerResolution { short_side }) => {
                let max_bytes = match self.size_sent() {
                    SizeChoice::FitTo { max_bytes } => max_bytes,
                    _ => self.room_bytes,
                };
                VideoOutcome::NeedsLowerResolution {
                    max_bytes,
                    from_short_side: self.facts.video.map_or(0, |facts| facts.short_side()),
                    short_side,
                }
            }
            Err(refusal) => VideoOutcome::Refused(refusal),
        }
    }

    /// Whether Save can take these choices with `trim`: the plan refuses nothing (a choice that
    /// changes nothing is fine), and an expected size fits what the message has left (an
    /// automatic size is held to the room itself, measured once it ran).
    #[must_use]
    pub fn plannable(&self, trim: Option<TrimRange>, anonymize: Anonymize) -> bool {
        match self.plan(trim, anonymize) {
            Ok(plan) if plan.compaction.is_some() => true,
            Ok(plan) => plan.expected.bytes <= self.room_bytes,
            Err(refusal) => refusal == ExportRefusal::NothingToDo,
        }
    }

    /// An automatic size's caption: what it will try and its bound, or why it won't compact.
    fn compaction_outcome(&self, plan: &ExportPlan, trim: Option<TrimRange>) -> VideoOutcome {
        let lean = matches!(
            self.size,
            SizeChoice::Automatic {
                only_if_large: true,
                ..
            }
        ) && !video_plan::is_large(&self.facts, trim);
        let over = video_plan::part_bytes(&self.facts, trim) > self.room_bytes;
        match (plan.compaction, self.size) {
            (Some(_), SizeChoice::Smaller { .. }) => VideoOutcome::Smaller {
                frame_rate: self.lower_frame_rate(),
                room_bytes: self.room_bytes,
            },
            (Some(_), _) if over => VideoOutcome::CompactToFit {
                room_bytes: self.room_bytes,
            },
            (Some(_), _) => VideoOutcome::Compact {
                bytes: plan.expected.bytes,
            },
            (None, _) if lean => VideoOutcome::AlreadyEfficient,
            (None, _) => VideoOutcome::CannotCompact,
        }
    }
}
