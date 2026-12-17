//! FFI for how a link that has a card is drawn and for the portrait tile
//! (`docs/papo-link-cards-design.md` §2.1 and §4.8). Translates only: the rules are
//! `papo_sdk_ui`'s `card_links` and `link_preview::tile`.

use std::sync::Arc;

use papo_sdk_ui as ui;

use crate::content::{FfiBlock, FfiContent};
use crate::error::FfiError;
use crate::link_previews::FfiLinkCard;
use crate::message::FfiMessage;
use crate::presentation_media::{FfiMediaBounds, FfiMediaBox};

/// The setting "Links that have a card"; per device, like Embed size.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCardLinkSetting {
    /// Drawn whole.
    Whole,
    /// Alone on its line: that one line, cut at its end. In a sentence: host and 24 characters.
    OneLine,
    /// Alone on its line: not drawn, the card ends with its address. In a sentence: as One line.
    #[default]
    InCard,
}
impl From<FfiCardLinkSetting> for ui::CardLinkSetting {
    fn from(value: FfiCardLinkSetting) -> Self {
        match value {
            FfiCardLinkSetting::Whole => Self::Whole,
            FfiCardLinkSetting::OneLine => Self::OneLine,
            FfiCardLinkSetting::InCard => Self::InCard,
        }
    }
}

/// The address line that ends a card: the host never cut, the rest cut at its end natively.
#[derive(Clone, uniffi::Record)]
pub struct FfiCardAddress {
    /// The link's real host.
    pub host: String,
    /// Path and query after the host; empty for a site's root.
    pub rest: String,
    /// The whole address a press opens by the link rules.
    pub address: String,
}
impl From<ui::CardAddress> for FfiCardAddress {
    fn from(value: ui::CardAddress) -> Self {
        Self {
            host: value.host,
            rest: value.rest,
            address: value.address,
        }
    }
}

#[uniffi::export]
impl FfiLinkCard {
    /// The address line this card ends with under `setting`, if any.
    #[must_use]
    pub fn address(&self, setting: FfiCardLinkSetting) -> Option<FfiCardAddress> {
        ui::card_address(self.inner(), setting.into()).map(Into::into)
    }

    /// Whether the card, drawn with its portrait tile, offers Read more and Preview: pass
    /// whether the text was cut at the lines it was given.
    #[must_use]
    pub fn can_preview_with_tile(&self, body_clipped: bool) -> bool {
        self.inner().can_preview_with_tile(body_clipped)
    }

    /// The portrait tile's box, `tile_width_pt` wide within `bounds`; `None` when the card
    /// keeps its media under the text.
    ///
    /// # Errors
    /// Returns `FfiError::InvalidInput` if a bound is nonfinite or nonpositive.
    pub fn tile_box(
        &self,
        tile_width_pt: f32,
        bounds: FfiMediaBounds,
    ) -> Result<Option<FfiMediaBox>, FfiError> {
        Ok(self
            .inner()
            .tile_box(tile_width_pt, bounds.try_into()?)
            .map(Into::into))
    }
}

#[uniffi::export]
impl FfiContent {
    /// The blocks to draw for `message` when its previews are shown, under `setting`; `None`
    /// when they are this content's own. Copies, edits and search keep using [`Self::blocks`].
    #[must_use]
    pub fn card_link_blocks(
        &self,
        message: &Arc<FfiMessage>,
        setting: FfiCardLinkSetting,
    ) -> Option<Vec<FfiBlock>> {
        let previews = ui::link_previews(&message.inner);
        ui::card_link_content(&self.inner, &previews, setting.into())
            .map(|drawn| drawn.blocks.iter().map(Into::into).collect())
    }
}

/// Whether a card's other parts sit beside a tile (else it stacks: tile, then the rest).
#[uniffi::export]
#[must_use]
pub fn tile_beside(card_width_pt: f32, tile_width_pt: f32, gap_pt: f32) -> bool {
    ui::tile_beside(card_width_pt, tile_width_pt, gap_pt)
}

/// The most text lines a card shows beside its tile; the client measures how many fit.
#[uniffi::export]
#[must_use]
pub fn tile_max_body_lines() -> u32 {
    u32::from(ui::TILE_MAX_BODY_LINES)
}

#[cfg(test)]
mod tests;
