//! Native access to the SDK's display-only link projection and portrait geometry.

use papo_sdk_ui as ui;

use crate::content::{FfiBlock, FfiContent};
use crate::link_previews::FfiLinkCard;
use crate::message::FfiMessage;
use crate::presentation_media::FfiMediaBox;

/// Device preference for links with visible cards.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiLinkDisplay {
    /// Keep full links.
    Whole,
    /// Ellipsize standalone links.
    OneLine,
    /// Move standalone links into cards.
    InCard,
}

impl From<FfiLinkDisplay> for ui::LinkDisplay {
    fn from(display: FfiLinkDisplay) -> Self {
        match display {
            FfiLinkDisplay::Whole => Self::Whole,
            FfiLinkDisplay::OneLine => Self::OneLine,
            FfiLinkDisplay::InCard => Self::InCard,
        }
    }
}

/// Display-only paragraphs with indices of standalone links.
#[derive(uniffi::Record)]
pub struct FfiCardText {
    /// Text for drawing only.
    pub blocks: Vec<FfiBlock>,
    /// Top-level block indices to ellipsize.
    pub single_lines: Vec<u64>,
}

/// Destination shown below a card.
#[derive(uniffi::Record)]
pub struct FfiCardAddress {
    /// Always shown whole.
    pub host: String,
    /// Ellipsized if necessary.
    pub rest: String,
}

#[uniffi::export]
impl FfiContent {
    /// A card-aware display tree, or none to use the original blocks.
    #[must_use]
    pub fn card_text(&self, message: &FfiMessage, display: FfiLinkDisplay) -> Option<FfiCardText> {
        let shown = ui::LinkDisplay::from(display).text(&message.inner, &self.inner)?;
        Some(FfiCardText {
            blocks: shown.content.blocks.iter().map(Into::into).collect(),
            single_lines: shown
                .single_lines
                .into_iter()
                .map(|index| index as u64)
                .collect(),
        })
    }
}

#[uniffi::export]
impl FfiLinkCard {
    /// The card's optional address line.
    #[must_use]
    pub fn address_line(&self, display: FfiLinkDisplay) -> Option<FfiCardAddress> {
        let address = ui::LinkDisplay::from(display).address(&self.inner)?;
        Some(FfiCardAddress {
            host: address.host,
            rest: address.rest,
        })
    }

    /// The portrait box reserved from metadata alone, in device-independent points.
    #[must_use]
    pub fn portrait_tile(&self, max_width_pt: f32, max_height_pt: f32) -> Option<FfiMediaBox> {
        ui::portrait_tile(
            &self.inner,
            ui::MediaBounds {
                max_width_pt,
                max_height_pt,
            },
        )
        .map(Into::into)
    }
}
