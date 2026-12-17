//! A post's quoted post, one level deep (`papo-link-cards-design.md` §4.1): a block with a
//! 1 pt `line.subtle` edge on `surface.sidebar`, `radius.card`, padding 8 / 10; its head (the
//! name, the handle in `text.muted`) and its text at `type.small` in `text.secondary`, three
//! lines at most in a row and whole, selectable, in Quick Preview. A quote inside a quote is
//! never drawn: the SDK keeps one level. The server sends no picture for the quoted author, so
//! that part is left out. Pure.

use papo_sdk_ui::LinkCard;
use rune::{El, col, row, text};

use super::more::QUOTE_FONT;
use super::prose::prose;
use crate::design::{
    CARD_HEAD_GAP_PT, CARD_QUOTE_PAD_PT, Look, PILL_OUTLINE_PT, RADIUS_CARD, SPACE_XS, TYPE_SMALL,
    TYPE_SMALL_MEDIUM,
};
use crate::message_media::received::MediaAt;
use crate::timeline::TimelineHost;

/// Where a quote is drawn.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum QuoteIn {
    /// A card's row: three lines, not selectable.
    Row,
    /// Quick Preview: whole, selectable, its links working.
    Preview,
}

/// The card's quoted post, when it has one.
pub(crate) fn quotation<S: TimelineHost>(
    card: &LinkCard,
    at: MediaAt,
    shown_in: QuoteIn,
    look: &Look,
) -> Option<El> {
    let quote = card.details.quote.as_ref()?;
    let palette = look.palette;
    let mut block = col()
        .w_full()
        .gap(look.space(SPACE_XS))
        .py(CARD_QUOTE_PAD_PT.0)
        .px(CARD_QUOTE_PAD_PT.1)
        .radius(look.radius(RADIUS_CARD))
        .fill(palette.surface_sidebar)
        .border(PILL_OUTLINE_PT, palette.line_subtle);
    if quote.author_name.is_some() || quote.author_handle.is_some() {
        let mut head = row().w_full().items_center().gap(CARD_HEAD_GAP_PT);
        if let Some(name) = &quote.author_name {
            head = head.child(
                text(name.clone())
                    .font(look.font(TYPE_SMALL_MEDIUM))
                    .color(palette.text_primary)
                    .truncate()
                    .min_w(0.0)
                    .shrink()
                    .selectable(shown_in == QuoteIn::Preview),
            );
        }
        if let Some(handle) = &quote.author_handle {
            head = head.child(
                text(handle.clone())
                    .font(look.font(TYPE_SMALL))
                    .color(palette.text_muted)
                    .truncate()
                    .grow(1.0)
                    .min_w(0.0)
                    .selectable(shown_in == QuoteIn::Preview),
            );
        }
        block = block.child(head);
    }
    if let Some(value) = &quote.text {
        let words = match shown_in {
            QuoteIn::Row => text(value.clone())
                .w_full()
                .max_lines(LinkCard::QUOTE_LINES as usize),
            QuoteIn::Preview => prose::<S>(value, at, look),
        };
        block = block.child(
            words
                .font(look.font(QUOTE_FONT))
                .color(palette.text_secondary),
        );
    }
    Some(block)
}
