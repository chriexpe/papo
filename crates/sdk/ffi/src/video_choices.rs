//! A video's choices in an editor, over the boundary (`papo_sdk::video_choices`): its cut, its
//! size held to what the message has left, its frame rate and resolution consent, and what the
//! SDK's plan says of them now. A client draws them; it never re-derives a rule. Also the size
//! Compact videos gives a newly attached video.
use crate::{
    attachment_edit::{FfiAnonymize, FfiAttachmentEdit, FfiSizeChoice, FfiTrimRange},
    attachment_inspection::FfiTrimGrid,
    error::FfiError,
    export_facts::FfiFrameRate,
    export_inspection::FfiExportInspection,
    video_outcome::{FfiCutLine, FfiVideoOutcome},
};
use papo_sdk_ui::sdk::{
    self,
    video_choices::{CompactVideos, VideoChoices},
};
use std::sync::{Arc, Mutex, PoisonError};

/// One video's choices while its editor is open. Every method is quick and pure.
#[derive(uniffi::Object)]
pub struct FfiVideoChoices {
    inner: Mutex<VideoChoices>,
}

/// What an attached video carries by default (a device setting).
#[derive(Clone, Copy, Debug, uniffi::Enum)]
pub enum FfiCompactVideos {
    /// Sent as it is.
    Off,
    /// Compacted at its own resolution and frame rate, when large and worth it.
    KeepQuality,
    /// Made smaller: frame rate first, then quality and resolution.
    Smaller,
}

impl From<FfiCompactVideos> for CompactVideos {
    fn from(value: FfiCompactVideos) -> Self {
        match value {
            FfiCompactVideos::Off => Self::Off,
            FfiCompactVideos::KeepQuality => Self::KeepQuality,
            FfiCompactVideos::Smaller => Self::Smaller,
        }
    }
}

impl FfiVideoChoices {
    fn with<T>(&self, read: impl FnOnce(&mut VideoChoices) -> T) -> T {
        read(&mut self.inner.lock().unwrap_or_else(PoisonError::into_inner))
    }
}

fn trim_of(trim: Option<FfiTrimRange>) -> Option<sdk::TrimRange> {
    trim.map(Into::into)
}

#[uniffi::export]
impl FfiVideoChoices {
    /// The choices `edit` holds for the video `inspection` probed, with `room_bytes` left in its
    /// message.
    ///
    /// # Errors
    /// `edit` holds a value from a newer SDK this binding can't read.
    #[uniffi::constructor]
    pub fn new(
        inspection: &Arc<FfiExportInspection>,
        edit: FfiAttachmentEdit,
        room_bytes: u64,
    ) -> Result<Arc<Self>, FfiError> {
        let edit: sdk::AttachmentEdit = edit.try_into()?;
        let probed = inspection.inner();
        Ok(Arc::new(Self {
            inner: Mutex::new(VideoChoices::new(
                probed.facts.clone(),
                probed.capabilities,
                &edit,
                room_bytes,
            )),
        }))
    }

    /// The grid the trim's handles snap to: one frame. None for a video too short to trim.
    #[must_use]
    pub fn grid(&self) -> Option<Arc<FfiTrimGrid>> {
        self.with(|video| video.grid())
            .map(|inner| Arc::new(FfiTrimGrid { inner }))
    }

    /// Whether Size is offered: this device re-encodes.
    #[must_use]
    pub fn offers_size(&self) -> bool {
        self.with(|video| video.offers_size())
    }

    /// Whether Fit to size is offered: it re-encodes and the message has room.
    #[must_use]
    pub fn offers_fit(&self) -> bool {
        self.with(|video| video.offers_fit())
    }

    /// What the message has left for this file, in bytes (at most the attachment limit).
    #[must_use]
    pub fn room_bytes(&self) -> u64 {
        self.with(|video| video.room_bytes)
    }

    /// The ceilings Fit offers, in bytes.
    #[must_use]
    pub fn fit_choices(&self) -> Vec<u64> {
        self.with(|video| video.fit_choices())
    }

    /// The size chosen (Fit's ceiling as picked, before the message's room).
    #[must_use]
    pub fn size(&self) -> FfiSizeChoice {
        self.with(|video| video.size).into()
    }

    /// Chooses `size`; a new ceiling asks again for a lower resolution.
    ///
    /// # Errors
    /// `size` is a value from a newer SDK this binding can't read.
    pub fn choose_size(&self, size: FfiSizeChoice) -> Result<(), FfiError> {
        let size = size.try_into()?;
        self.with(|video| video.choose_size(size));
        Ok(())
    }

    /// Whether "Cut exactly here" is on.
    #[must_use]
    pub fn cuts_exactly(&self) -> bool {
        self.with(|video| video.cut == sdk::TrimCut::Exact)
    }

    /// Turns "Cut exactly here" on or off.
    pub fn set_cut_exactly(&self, exact: bool) {
        self.with(|video| {
            video.cut = if exact {
                sdk::TrimCut::Exact
            } else {
                sdk::TrimCut::Lossless
            };
        });
    }

    /// Whether "Cut exactly here" is offered for `trim`.
    ///
    /// # Errors
    /// `anonymize` is a value from a newer SDK this binding can't read.
    pub fn offers_exact(
        &self,
        trim: Option<FfiTrimRange>,
        anonymize: FfiAnonymize,
    ) -> Result<bool, FfiError> {
        let anonymize = anonymize.try_into()?;
        Ok(self.with(|video| video.offers_exact(trim_of(trim), anonymize)))
    }

    /// The lower frame rate Fit offers, when the source runs above 30.
    #[must_use]
    pub fn lower_frame_rate(&self) -> Option<FfiFrameRate> {
        self.with(|video| video.lower_frame_rate()).map(Into::into)
    }

    /// Whether Fit lowers the frame rate to at most 30.
    #[must_use]
    pub fn frame_rate_lowered(&self) -> bool {
        self.with(|video| video.frame_rate == sdk::FrameRateChoice::AtMost30)
    }

    /// Lowers Fit's frame rate to at most 30, or keeps the source's.
    pub fn set_frame_rate_lowered(&self, lowered: bool) {
        self.with(|video| {
            video.frame_rate = if lowered {
                sdk::FrameRateChoice::AtMost30
            } else {
                sdk::FrameRateChoice::Source
            };
        });
    }

    /// The shorter side agreed to, in pixels.
    #[must_use]
    pub fn allow_height(&self) -> Option<u32> {
        self.with(|video| video.allow_height)
    }

    /// Agrees to sending at `short_side`p, or takes the agreement back.
    pub fn set_allow_height(&self, short_side: Option<u32>) {
        self.with(|video| video.allow_height = short_side);
    }

    /// How `trim` lands, for a trimmed video.
    ///
    /// # Errors
    /// `anonymize` is a value from a newer SDK this binding can't read.
    pub fn cut_line(
        &self,
        trim: FfiTrimRange,
        anonymize: FfiAnonymize,
    ) -> Result<FfiCutLine, FfiError> {
        let anonymize = anonymize.try_into()?;
        Ok(self
            .with(|video| video.cut_line(trim.into(), anonymize))
            .into())
    }

    /// What the plan says of these choices with `trim` now.
    ///
    /// # Errors
    /// `anonymize` is a value from a newer SDK this binding can't read.
    pub fn outcome(
        &self,
        trim: Option<FfiTrimRange>,
        anonymize: FfiAnonymize,
    ) -> Result<FfiVideoOutcome, FfiError> {
        let anonymize = anonymize.try_into()?;
        Ok(self
            .with(|video| video.outcome(trim_of(trim), anonymize))
            .into())
    }

    /// Whether Save can take these choices with `trim`: the plan accepts them within the room.
    ///
    /// # Errors
    /// `anonymize` is a value from a newer SDK this binding can't read.
    pub fn plannable(
        &self,
        trim: Option<FfiTrimRange>,
        anonymize: FfiAnonymize,
    ) -> Result<bool, FfiError> {
        let anonymize = anonymize.try_into()?;
        Ok(self.with(|video| video.plannable(trim_of(trim), anonymize)))
    }

    /// `base` (the tile's edit: its name and anonymize stay) with `trim` and these choices.
    ///
    /// # Errors
    /// `base` holds a value from a newer SDK this binding can't read.
    pub fn edit(
        &self,
        base: FfiAttachmentEdit,
        trim: Option<FfiTrimRange>,
    ) -> Result<FfiAttachmentEdit, FfiError> {
        let base: sdk::AttachmentEdit = base.try_into()?;
        let chosen = self.with(|video| video.edit(trim_of(trim), base.anonymize));
        Ok(sdk::AttachmentEdit {
            trim: chosen.trim,
            cut: chosen.cut,
            size: chosen.size,
            allow_height: chosen.allow_height,
            frame_rate: chosen.frame_rate,
            ..base
        }
        .into())
    }
}

/// The size `level` gives a newly attached video of `size_bytes`, `room_bytes` being what its
/// message has left; none keeps it as it is.
#[uniffi::export]
#[must_use]
pub fn compact_videos_size(
    level: FfiCompactVideos,
    size_bytes: u64,
    room_bytes: u64,
) -> Option<FfiSizeChoice> {
    CompactVideos::from(level)
        .new_video_size(size_bytes, room_bytes)
        .map(Into::into)
}

/// What a message has left for one more file, in bytes, when its other files take
/// `held_bytes`.
#[uniffi::export]
#[must_use]
pub fn attachment_room_bytes(held_bytes: u64) -> u64 {
    sdk::MAX_MESSAGE_ATTACHMENT_BYTES.saturating_sub(held_bytes)
}

/// The most one file may weigh, in bytes: a larger original can't go as it is.
#[uniffi::export]
#[must_use]
pub fn attachment_limit_bytes() -> u64 {
    sdk::MAX_ATTACHMENT_BYTES
}

/// The most a video may weigh that is trimmed or made smaller before it is sent, in bytes: one over
/// [`attachment_limit_bytes`] can go only like that.
#[uniffi::export]
#[must_use]
pub fn editable_video_limit_bytes() -> u64 {
    sdk::MAX_EDITABLE_VIDEO_BYTES
}

/// The most files one message may carry.
#[uniffi::export]
#[must_use]
pub fn message_attachment_limit() -> u32 {
    u32::try_from(sdk::MAX_ATTACHMENTS_PER_MESSAGE).unwrap_or(u32::MAX)
}
