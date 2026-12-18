//! A provider's marks on its card (`docs/design.md` §15.2, §15.3): the provider line with its
//! relayed site icon or fallback initial, and the chip on a player's
//! poster. Pure.

use super::drawing::Drawing;
use crate::media_store::MediaKey;
use papo_sdk::MediaSource;
use rune::{Color, El, el, row, text};

use crate::design::{
    LETTER_TILE_PT, LETTER_TILE_RADIUS_PT, Look, PROVIDER_CHIP_GAP_PT, PROVIDER_CHIP_INSET_PT,
    PROVIDER_CHIP_PAD_PT, PROVIDER_CHIP_PT, PROVIDER_LINE_GAP_PT, TYPE_LETTER_TILE, TYPE_SMALL,
    TYPE_SMALL_MEDIUM,
};
use crate::message_media::glass;
use crate::strings;

/// The provider line: the letter tile, then the provider's name and the author's.
pub(super) fn provider_line(drawing: &Drawing<'_>) -> Option<El> {
    let card = drawing.card;
    let words = match (&card.provider, &card.author) {
        (Some(provider), Some(author)) => strings::embed_provider_author(provider, author),
        (Some(name), None) | (None, Some(name)) => name.clone(),
        (None, None) => return None,
    };
    Some(named_line(words, drawing))
}

/// A provider line of `words` (a provider's name, with what a kind adds after it), led by
/// the letter tile of its first letter.
pub(super) fn named_line(words: String, drawing: &Drawing<'_>) -> El {
    let look = drawing.look;
    row()
        .w_full()
        .gap(PROVIDER_LINE_GAP_PT)
        .items_center()
        .child(site_tile(drawing, &words, LETTER_TILE_PT))
        .child(
            text(words)
                .font(look.font(TYPE_SMALL))
                .color(look.palette.text_muted)
                .truncate()
                .grow(1.0)
                .min_w(0.0),
        )
}

/// Use the same-sized fallback until a relayed icon has actually decoded.
pub(crate) fn site_tile(drawing: &Drawing<'_>, name: &str, side_pt: f32) -> El {
    if let Some(MediaSource::EmbedPicture { embed, picture }) = drawing.card.details.site_icon {
        let key = MediaKey::gallery(drawing.at.account, embed, picture);
        if let Some(icon) = drawing
            .style
            .view
            .get(key)
            .and_then(|shown| shown.picture(false))
        {
            return el()
                .size(side_pt, side_pt)
                .a11y_hidden()
                .pixels_fit(icon.pixels(), rune::SurfaceFit::Fit);
        }
    }
    letter_tile_sized(name, drawing.rule, side_pt)
}

/// A 12 pt tile in `fill` with the first letter of `name`.
pub(crate) fn letter_tile(name: &str, fill: Color) -> El {
    letter_tile_sized(name, fill, LETTER_TILE_PT)
}

/// [`letter_tile`] `side_pt` square (the 16 pt favicon of Quick Preview's header), its corner
/// and its letter in proportion to the 12 pt tile's.
pub(crate) fn letter_tile_sized(name: &str, fill: Color, side_pt: f32) -> El {
    let ratio = side_pt / LETTER_TILE_PT;
    let letter: String = name
        .chars()
        .find(|c| c.is_alphanumeric())
        .map(|c| c.to_uppercase().collect())
        .unwrap_or_default();
    // The letter takes whichever of white and black reads on the tile.
    let ink = if crate::design::contrast(Color::WHITE, fill)
        >= crate::design::contrast(Color::BLACK, fill)
    {
        Color::WHITE
    } else {
        Color::BLACK
    };
    let style = TYPE_LETTER_TILE.0;
    let letter_pt = style.size * ratio;
    el().size(side_pt, side_pt)
        .radius(LETTER_TILE_RADIUS_PT * ratio)
        .fill(fill)
        .center()
        .a11y_hidden()
        .child(
            text(letter)
                .font(rune::TextStyle::new(letter_pt, style.weight).lh(letter_pt))
                .color(ink),
        )
}

/// The chip at a poster's top left naming whose player it is, on dark glass.
pub(super) fn provider_chip(provider: &str, tile: Color, look: &Look) -> El {
    el().pin(
        Some(PROVIDER_CHIP_INSET_PT),
        Some(PROVIDER_CHIP_INSET_PT),
        None,
        None,
    )
    .a11y_hidden()
    .child(glass(
        row()
            .h(PROVIDER_CHIP_PT)
            .pl(PROVIDER_CHIP_PAD_PT.0)
            .pr(PROVIDER_CHIP_PAD_PT.1)
            .gap(PROVIDER_CHIP_GAP_PT)
            .items_center()
            .radius(PROVIDER_CHIP_PT / 2.0)
            .child(letter_tile(provider, tile))
            .child(
                text(provider.to_owned())
                    .font(look.font(TYPE_SMALL_MEDIUM))
                    .color(Color::WHITE)
                    .truncate(),
            ),
    ))
}
