//! A post and a community post in their rows (`papo-link-cards-design.md` §4.1, §4.2).
//!
//! A post reads like a message: its head row (the author's picture, name and handle, the
//! provider at the end), its text in body type and `text.primary` up to eight lines, its album,
//! its quoted post, and its time. A community post is a post with a headline: the community's
//! round mark, its name and "by {author}" lead it, the headline sits a step above body, its
//! text is three lines of `text.secondary`, its first picture counts the others, and its
//! footer is Read more and the day. A post the server did not name an author for draws its
//! provider line and title as today's card does. Pure.

use rune::{El, row, text};

use super::dates;
use super::drawing::Drawing;
use super::head::{Head, author_picture, head_row, provider_name};
use super::provider_marks::provider_line;
use super::quote::{QuoteIn, quotation};
use crate::design::{CARD_AUTHOR_PT, SPACE_MD, TYPE_BODY_STRONG, TYPE_CAPTION, TYPE_TITLE};
use crate::strings;
use crate::timeline::TimelineHost;

fn provider_mark(drawing: &Drawing<'_>) -> Option<(String, El)> {
    let name = provider_name(drawing.card)?;
    let tile = super::provider_marks::site_tile(drawing, &name, crate::design::LETTER_TILE_PT);
    Some((name, tile))
}

/// A post's parts.
pub(super) fn post<S: TimelineHost>(drawing: &Drawing<'_>) -> Vec<El> {
    let card = drawing.card;
    let look = drawing.look;
    let details = &card.details;
    let mut parts = Vec::new();
    if details.author_name.is_some() || details.author_handle.is_some() {
        parts.push(head_row(
            Head {
                lead: author_picture(card, drawing.at, CARD_AUTHOR_PT, drawing.style, look),
                name: details.author_name.clone(),
                detail: details.author_handle.clone(),
                provider: provider_mark(drawing),
            },
            look,
        ));
    } else {
        parts.extend(provider_line(drawing));
        if let Some(title) = &card.title {
            parts.push(drawing.title::<S>(title, TYPE_BODY_STRONG));
        }
    }
    parts.extend(drawing.body(look.palette.text_primary));
    if details.quote.is_none() && !card.fields.is_empty() {
        parts.push(super::drawing::fields(card, false, look));
    }
    parts.extend(drawing.read_more::<S>());
    parts.extend(media_and_quote::<S>(drawing));
    parts.extend(
        details
            .published_at
            .as_deref()
            .and_then(|instant| dates::published(instant, drawing.style))
            .map(|when| caption(when, drawing)),
    );
    parts
}

/// A community post's parts.
pub(super) fn community<S: TimelineHost>(drawing: &Drawing<'_>) -> Vec<El> {
    let card = drawing.card;
    let look = drawing.look;
    let mut parts = Vec::new();
    if let Some(community) = &card.details.community {
        parts.push(head_row(
            Head {
                lead: author_picture(card, drawing.at, CARD_AUTHOR_PT, drawing.style, look),
                name: Some(community.clone()),
                detail: card.author.as_deref().map(strings::card_by),
                provider: provider_mark(drawing),
            },
            look,
        ));
    } else {
        parts.extend(provider_line(drawing));
    }
    if let Some(title) = &card.title {
        parts.push(drawing.title::<S>(title, TYPE_TITLE));
    }
    parts.extend(drawing.body(look.palette.text_secondary));
    parts.extend(media_and_quote::<S>(drawing));
    let day = card
        .details
        .published_at
        .as_deref()
        .and_then(|instant| dates::day(instant, drawing.style));
    let more = drawing.read_more::<S>();
    if more.is_some() || day.is_some() {
        parts.push(
            row()
                .w_full()
                .items_center()
                .gap(look.space(SPACE_MD))
                .children(more)
                .children(day.map(|day| caption(day, drawing))),
        );
    }
    parts
}

/// The pictures and the quoted post, in the order they belong: a quote's own pictures follow
/// it.
fn media_and_quote<S: TimelineHost>(drawing: &Drawing<'_>) -> Vec<El> {
    let card = drawing.card;
    let pictures = pictures::<S>(drawing);
    let quote = quotation::<S>(card, drawing.at, QuoteIn::Row, drawing.look);
    if card.details.media_from_quote {
        quote.into_iter().chain(pictures).collect()
    } else {
        pictures.into_iter().chain(quote).collect()
    }
}

/// The post's album, else its own picture, clip or poster.
fn pictures<S: TimelineHost>(drawing: &Drawing<'_>) -> Option<El> {
    if drawing.tile.is_some() {
        return None;
    }
    super::gallery::row_pictures::<S>(
        drawing.at,
        drawing.card,
        drawing.bounds,
        drawing.style,
        drawing.look,
    )
    .or_else(|| drawing.picture::<S>())
}

/// A date line in `type.caption`, `text.muted`.
fn caption(words: String, drawing: &Drawing<'_>) -> El {
    text(words)
        .font(drawing.look.font(TYPE_CAPTION))
        .color(drawing.look.palette.text_muted)
        .truncate()
}
