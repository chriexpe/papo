//! Portrait geometry for timeline cards only. Quick Preview keeps its full-size media.
//! Use the same text width and line count to decide what both Read more and the menu offer.

use papo_sdk_ui::{CardKind, LinkCard, MediaBounds, MediaBox, card_box, portrait_tile};
use rune::{El, col, row};

use super::drawing::Drawing;
use crate::design::{
    CARD_AUTHOR_PT, Look, MESSAGE_BLOCK_GAP, PORTRAIT_COLUMN_PT, PORTRAIT_GAP_PT, PORTRAIT_LINES,
    PORTRAIT_WIDTH_PT, READ_MORE_PT, TYPE_BODY, TYPE_BODY_STRONG, TYPE_CAPTION, TYPE_TITLE,
};
use crate::message_media::{inner_edge, single_box};
use crate::timeline::TimelineHost;

pub(super) fn tile(card: &LinkCard, mut bounds: MediaBounds) -> Option<MediaBox> {
    bounds.max_width_pt = bounds.max_width_pt.min(PORTRAIT_WIDTH_PT);
    portrait_tile(card, bounds)
}

pub(super) fn row_box(card: &LinkCard, bounds: MediaBounds) -> Option<MediaBox> {
    tile(card, bounds).or_else(|| card_box(card, bounds))
}

/// Actual text column and line budget. Stacking restores the usual limits.
pub(super) fn column(card: &LinkCard, bounds: MediaBounds, look: &Look) -> (f32, u32) {
    let normal = (bounds.max_width_pt, card.kind.body_lines());
    let Some(poster) = tile(card, bounds) else {
        return normal;
    };
    let width = bounds.max_width_pt - poster.width_pt - PORTRAIT_GAP_PT;
    let scale = (look.font(TYPE_BODY).size / TYPE_BODY.0.size).max(1.0);
    if width < PORTRAIT_COLUMN_PT * scale || !card.fields.is_empty() || card.details.quote.is_some()
    {
        return normal;
    }
    let gap = look.space(MESSAGE_BLOCK_GAP);
    let mut remaining =
        poster.height_pt - CARD_AUTHOR_PT.max(look.font(TYPE_BODY).line_height) - gap;
    let named_post = card.kind == CardKind::Post
        && (card.details.author_name.is_some() || card.details.author_handle.is_some());
    if let Some(title) = &card.title
        && !named_post
    {
        let font = match card.kind {
            CardKind::Article | CardKind::CommunityPost => TYPE_TITLE,
            _ => TYPE_BODY_STRONG,
        };
        if super::more::cut(Some(title), font, 2, width, look) {
            return normal;
        }
        remaining -= 2.0 * look.font(font).line_height + gap;
    }
    if card.footer.is_some() || card.details.published_at.is_some() {
        remaining -= look.font(TYPE_CAPTION).line_height + gap;
    }
    if card.description.is_some() {
        remaining -= READ_MORE_PT + gap;
    }
    let line = look.font(super::more::body_font(card.kind)).line_height;
    let mut lines = 0;
    while lines < PORTRAIT_LINES && remaining >= line {
        remaining -= line;
        lines += 1;
    }
    if lines == 0 { normal } else { (width, lines) }
}

/// A gallery's only photo keeps its viewer index. Clips retain the inline player.
pub(super) fn layout<S: TimelineHost>(
    drawing: &Drawing<'_>,
    poster: MediaBox,
    parts: Vec<El>,
) -> El {
    let gap = drawing.look.space(MESSAGE_BLOCK_GAP);
    let picture = if drawing.card.row_picture_count() == 1 {
        super::gallery::cell::<S>(
            drawing.at,
            drawing.card,
            0,
            single_box(poster, drawing.look),
            0,
            drawing.style,
            drawing.look,
        )
        .child(inner_edge(drawing.look))
    } else {
        super::view::picture::<S>(drawing, poster)
    };
    let words = col().min_w(0.0).gap(gap).children(parts);
    if column(drawing.card, drawing.bounds, drawing.look).0 < drawing.bounds.max_width_pt {
        row()
            .w_full()
            .items_start()
            .gap(PORTRAIT_GAP_PT)
            // Rune fits an aspect-ratio child to the row's cross axis. Reserve
            // the media height independently of the caption, even for a short title.
            .child(col().size(poster.width_pt, poster.height_pt).child(picture))
            .child(words.grow(1.0))
    } else {
        col().w_full().gap(gap).child(picture).child(words.w_full())
    }
}
