//! What a card's row cuts, and the Read more under it (`papo-link-cards-design.md` §2, §3.1).
//!
//! A card's row shows its text up to its kind's lines (the SDK's `CardKind::body_lines`) and a
//! quoted post up to three; the row's height is decided at its first layout, so the cut is
//! measured here, at the row's width and in the font the row draws it with, before anything is
//! placed. The row and the shell's menus measure through [`has_more`], so Read more and the
//! menus' Preview always agree: a card with nothing more to show offers neither. Pure.

use papo_sdk_ui::{CardKind, LinkCard, MediaBounds};
use rune::text::measure_lines;
use rune::{El, Tx, icon, row, text};

use super::CardPress;
use super::view::card_key;
use crate::design::{
    CARD_FIELD_COLUMN_GAP_PT, CARD_FIELD_VALUE_LINES, CARD_FIELDS_PER_ROW, CARD_QUOTE_PAD_PT, Font,
    Look, PILL_OUTLINE_PT, READ_MORE_GAP_PT, READ_MORE_ICON_PT, READ_MORE_PT, TYPE_BODY,
    TYPE_CAPTION_MEDIUM, TYPE_SMALL, TYPE_SMALL_MEDIUM,
};
use crate::icons::CHEVRON_RIGHT;
use crate::message_media::received::{MediaAt, MediaStyle, MediaSurface};
use crate::strings;
use crate::timeline::TimelineHost;

/// The body font used for measuring and drawing the row.
pub(crate) fn body_font(kind: CardKind) -> Font {
    match kind {
        CardKind::Post => TYPE_BODY,
        _ => TYPE_SMALL,
    }
}

/// The font a quoted post's text is drawn with in a row (§4.1).
pub(crate) const QUOTE_FONT: Font = TYPE_SMALL;

/// The width a quoted post's text wraps at: inside its edge and its padding.
pub(crate) fn quote_width(parts_pt: f32) -> f32 {
    (parts_pt - 2.0 * (CARD_QUOTE_PAD_PT.1 + PILL_OUTLINE_PT)).max(1.0)
}

/// What a row draws of `value` at `lines` lines in `font` at `width_pt`: all of it, cut by
/// the line clamp with its ellipsis, unless the last line it shows ends a paragraph; then
/// only those lines, with no ellipsis (Read more under it says there is more).
pub(crate) fn row_text(value: &str, font: Font, lines: u32, width_pt: f32, look: &Look) -> String {
    let drawn = measure_lines(value, look.font(font), Some(width_pt.max(1.0)));
    let last = lines as usize;
    let (Some((shown, _)), Some((next, _))) = (drawn.get(last.wrapping_sub(1)), drawn.get(last))
    else {
        return value.to_owned();
    };
    let ends_paragraph = value
        .get(shown.end..next.start)
        .is_some_and(|between| between.contains('\n'));
    if ends_paragraph {
        value[..shown.end].trim_end().to_owned()
    } else {
        value.to_owned()
    }
}

/// Whether `value` takes more than `lines` lines in `font` at `width_pt`.
fn cut(value: Option<&str>, font: Font, lines: u32, width_pt: f32, look: &Look) -> bool {
    value.is_some_and(|value| {
        let drawn = measure_lines(value, look.font(font), Some(width_pt.max(1.0)));
        drawn.len() > lines as usize
    })
}

/// Whether the card at a row whose parts may take `bounds` (`super::picture_bounds`) holds more
/// than the row shows: its text or its quoted post is cut, or it has more pictures than the
/// row's grid (`LinkCard::can_preview`). A card beside its portrait tile, `tile_width_pt` wide,
/// is measured as the column beside it draws (`super::portrait`).
pub(crate) fn has_more(
    card: &LinkCard,
    bounds: MediaBounds,
    tile_width_pt: f32,
    look: &Look,
) -> bool {
    if let Some(tile) = super::portrait::Tile::of(card, bounds, tile_width_pt, true, look) {
        return tile.has_more(card);
    }
    let parts_pt = bounds.max_width_pt;
    // A track's bar draws no text (§4.6), so its description is no reason to read more.
    let body = card.track.is_none()
        && cut(
            card.description.as_deref(),
            body_font(card.kind),
            card.kind.body_lines(),
            parts_pt,
            look,
        );
    let quote_text = card.details.quote.as_ref().and_then(|q| q.text.as_deref());
    let quote = cut(
        quote_text,
        QUOTE_FONT,
        LinkCard::QUOTE_LINES,
        quote_width(parts_pt),
        look,
    );
    let columns = f32::from(CARD_FIELDS_PER_ROW);
    let width = (parts_pt - (columns - 1.0) * CARD_FIELD_COLUMN_GAP_PT) / columns;
    let hidden = matches!(card.kind, CardKind::CommunityPost | CardKind::Video);
    let fields = card.track.is_none()
        && card.details.quote.is_none()
        && card.fields.iter().any(|field| {
            if hidden {
                return true;
            }
            cut(Some(&field.label), TYPE_CAPTION_MEDIUM, 1, width, look)
                || cut(
                    Some(&field.value),
                    TYPE_SMALL,
                    u32::from(CARD_FIELD_VALUE_LINES),
                    width,
                    look,
                )
        });
    card.can_preview(body, quote, fields)
}

/// Whether cards drawn with `style` offer Quick Preview at all: only the timeline's, where
/// the preview opens beside its card. Pins, search and confirmations draw the card only.
pub(crate) fn offers_preview(style: &MediaStyle) -> bool {
    style.interactive && style.surface == MediaSurface::Timeline
}

/// Read more (§2): `link` at 500 in `type.small` with a `chevron-right`, 22 tall, on its own
/// line. It opens Quick Preview. A pointer's control only, as the message's links are: the
/// keyboard reaches the same preview through the message's menu (§15.6), so it takes no focus
/// and leaves the message's.
pub(crate) fn read_more<S: TimelineHost>(at: MediaAt, card: &LinkCard, look: &Look) -> El {
    // "Read the whole post by …" names a post's author; other kinds say Read more.
    let author = match card.kind {
        CardKind::Post | CardKind::CommunityPost => card
            .details
            .author_name
            .as_deref()
            .or(card.author.as_deref()),
        _ => None,
    };
    let label = author.map_or_else(
        || strings::card_read_more().to_owned(),
        strings::card_read_more_label,
    );
    let ink = look.palette.link;
    row()
        .key(format!("{}-more", card_key(at)))
        .h(READ_MORE_PT)
        .items_center()
        .gap(READ_MORE_GAP_PT)
        .role("button")
        .label(label)
        .preserve_focus_on_press(true)
        .on_press(move |host: &mut S, tx: &mut Tx| {
            host.card_pressed(at, CardPress::Preview, tx);
        })
        .child(
            text(strings::card_read_more())
                .font(look.font(TYPE_SMALL_MEDIUM))
                .color(ink)
                .a11y_hidden(),
        )
        .child(icon(&CHEVRON_RIGHT, READ_MORE_ICON_PT).color(ink))
}
