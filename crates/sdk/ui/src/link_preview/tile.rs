//! The portrait tile (`docs/papo-link-cards-design.md` §4.8): when a card's one picture or
//! clip poster is tall, it becomes a tile at the card's left with the rest of the card beside
//! it. Owns the rule (which cards, the tile's box, when the column beside it is too narrow,
//! what counts as more to read, the most lines of text beside it); the tile's width, the gap,
//! measuring the lines that fit and the drawing are the client's. [`tile_body_lines`] counts
//! them for a client whose lines are one fixed height.

use super::{CardVideo, LinkCard};
use crate::media_box::{MediaBounds, MediaBox, MediaFit, MediaSize};

/// The column beside a tile is never narrower than this; a narrower one stacks the card
/// instead (the tile left-aligned, the rest under it).
const TILE_MIN_COLUMN_PT: f32 = 120.0;

/// The most text lines a card shows beside its tile, whatever its kind (§1's eight lines).
pub const TILE_MAX_BODY_LINES: u16 = 8;

/// A tile is at most this many times as tall as it is wide (9 : 16); a taller picture is
/// cropped to it from its centre.
const TILE_MAX_HEIGHT_PER_WIDTH: f32 = 16.0 / 9.0;

impl LinkCard {
    /// The size of the picture or clip that makes this card a portrait tile, or `None` when
    /// the card keeps its media under the text.
    ///
    /// A tile needs exactly one picture or a relayed clip, with a size the server sent, at
    /// most 3 : 4 (width over height; Christian, 2026-12-17). A provider's player, a track
    /// and an album keep today's layout, and so does a picture of unknown size.
    #[must_use]
    pub fn tile_media(&self) -> Option<(u32, u32)> {
        if self.track.is_some() || self.pictures.len() > 1 {
            return None;
        }
        // The picture the clients draw in the tile: a post's one gallery picture, else the card's.
        let shown = self.pictures.first().or(self.picture.as_ref());
        let size = match (&self.video, shown) {
            (Some(CardVideo::Provider(_)), _) | (None, None) => return None,
            (Some(CardVideo::Clip { size, .. }), _) => *size,
            (None, Some(picture)) => picture.size,
        };
        let (width_px, height_px) = match size {
            MediaSize::Exact {
                width_px,
                height_px,
            }
            | MediaSize::Shape {
                width_px,
                height_px,
            } => (width_px, height_px),
            MediaSize::Unknown => return None,
        };
        // 3 : 4 or taller, in whole numbers so a picture exactly 3 : 4 is a tile.
        let portrait = u64::from(width_px) * 4 <= u64::from(height_px) * 3;
        portrait.then_some((width_px, height_px))
    }

    /// The tile's box, `tile_width_pt` wide: as tall as the picture's shape, at most 9 : 16
    /// and at most `bounds.max_height_pt` (Embed size in its host), cropped to fill. `None`
    /// when [`LinkCard::tile_media`] is.
    #[must_use]
    pub fn tile_box(&self, tile_width_pt: f32, bounds: MediaBounds) -> Option<MediaBox> {
        let (picture_wide_px, picture_tall_px) = self.tile_media()?;
        let bounds = bounds.sane();
        let tile_wide_pt = finite_at_least_one(tile_width_pt).min(bounds.max_width_pt);
        #[expect(
            clippy::cast_precision_loss,
            reason = "a picture's side fits an f32 well enough to give its shape"
        )]
        let shape_tall_pt = tile_wide_pt * picture_tall_px as f32 / picture_wide_px as f32;
        let tile_tall_pt = shape_tall_pt
            .min(tile_wide_pt * TILE_MAX_HEIGHT_PER_WIDTH)
            .min(bounds.max_height_pt);
        Some(MediaBox {
            width_pt: tile_wide_pt.round().max(1.0),
            height_pt: tile_tall_pt.round().max(1.0),
            fit: MediaFit::Fill,
        })
    }
}

impl LinkCard {
    /// Whether a card drawn with its portrait tile holds more than it shows: its text is cut
    /// (`body_clipped`, measured by the client at the lines it gave it), it has a quoted post or
    /// fields, which the tile's column leaves out, or pictures its row does not show.
    #[must_use]
    pub fn can_preview_with_tile(&self, body_clipped: bool) -> bool {
        (body_clipped && self.description.is_some())
            || self.details.quote.is_some()
            || !self.fields.is_empty()
            || self.can_preview(false, false, false)
    }
}

/// Whether the card's other parts sit beside a tile `tile_width_pt` wide in a card
/// `card_width_pt` wide (its rule and lead gap already taken off), `gap_pt` apart: only when
/// that leaves them 120 points (`TILE_MIN_COLUMN_PT`).
#[must_use]
pub fn tile_beside(card_width_pt: f32, tile_width_pt: f32, gap_pt: f32) -> bool {
    card_width_pt - tile_width_pt - gap_pt >= TILE_MIN_COLUMN_PT
}

/// How many whole lines of the card's text fit beside its tile: `free_height_pt` is the
/// tile's height less the column's other parts (author, Read more, time), `line_height_pt`
/// one line of the text. At most [`TILE_MAX_BODY_LINES`]; none when nothing fits.
#[must_use]
pub fn tile_body_lines(free_height_pt: f32, line_height_pt: f32) -> u32 {
    if !(free_height_pt > 0.0 && line_height_pt > 0.0) {
        return 0;
    }
    let fitting = (free_height_pt / line_height_pt).floor();
    if fitting >= f32::from(TILE_MAX_BODY_LINES) {
        return u32::from(TILE_MAX_BODY_LINES);
    }
    #[expect(
        clippy::cast_possible_truncation,
        clippy::cast_sign_loss,
        reason = "a whole, non-negative count under eight"
    )]
    let lines = fitting as u32;
    lines
}

fn finite_at_least_one(value: f32) -> f32 {
    if value.is_finite() {
        value.max(1.0)
    } else {
        1.0
    }
}

#[cfg(test)]
mod tests;
