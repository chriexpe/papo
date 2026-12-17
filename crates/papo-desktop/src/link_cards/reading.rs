//! What Quick Preview shows of a card (`papo-link-cards-design.md` §3.2): only what the server
//! already sent, in order, the author (a post's picture, name and handle; an issue's state
//! and number), the title, the whole text (a step above body, line height 1.5, selectable, its
//! links working), the fields, the pictures (every one; a cell opens the viewer there), a
//! provider video's poster (play asks in the card's row, as §15.3 and §15.4
//! say), the whole quoted post, a repository's or an issue's meta row, and the time. The
//! header with its actions is the shell's. Pure.

use papo_sdk_ui::{CardKind, LinkCard};
use rune::{Color, El, Tx, col, el, icon, text};

use super::code;
use super::dates;
use super::drawing::{Drawing, fields};
use super::gallery::all_pictures;
use super::head::{Head, author_picture, head_row, state_pill};
use super::player::PlayerEvent;
use super::prose::prose;
use super::provider_marks::provider_chip;
use super::quote::{QuoteIn, quotation};
use super::{is_provider_video, player_of, provider_of};
use crate::design::{
    FOCUS_RING_PT, Look, PROVIDER_PLAY_HOVER_ALPHA, READER_AUTHOR_PT, READER_GAP_PT, READER_PAD_PT,
    TYPE_CAPTION, TYPE_READER, TYPE_TITLE, VIDEO_PLAY_ALPHA, VIDEO_PLAY_ICON_PT, VIDEO_PLAY_PT,
};
use crate::icons::PLAY;
use crate::message_media::received::{MediaAt, MediaSurface};
use crate::message_media::{inner_edge, single_box};
use crate::strings;
use crate::timeline::TimelineHost;

/// The key of the preview's text, which Select All selects.
pub(crate) const READER_TEXT_KEY: &str = "quick-preview-text";

/// The preview's body for the card `drawing` draws, at the card's place `row_at` in the
/// timeline; `drawing.at` is the same place on the Reader surface.
pub(crate) fn body<S: TimelineHost>(drawing: &Drawing<'_>, row_at: MediaAt) -> El {
    let card = drawing.card;
    let look = drawing.look;
    let mut blocks: Vec<El> = Vec::new();
    blocks.extend(author::<S>(drawing));
    if let Some(title) = title_of(card) {
        blocks.push(
            text(title.to_owned())
                .font(look.font(TYPE_TITLE))
                .color(look.palette.text_primary)
                .w_full()
                .selectable(true),
        );
    }
    if let Some(value) = &card.description {
        blocks.push(prose::<S>(value, drawing.at, look).font(look.font(TYPE_READER)));
    }
    if card.details.quote.is_none() && !card.fields.is_empty() {
        blocks.push(fields(card, true, look));
    }
    let quote = quotation::<S>(card, drawing.at, QuoteIn::Preview, look);
    let pictures = pictures::<S>(drawing, row_at);
    if card.details.media_from_quote {
        blocks.extend(quote);
        blocks.extend(pictures);
    } else {
        blocks.extend(pictures);
        blocks.extend(quote);
    }
    match card.kind {
        CardKind::Issue | CardKind::PullRequest => blocks.extend(code::issue_meta(card, look)),
        CardKind::Repository => blocks.extend(code::repository_meta(drawing)),
        _ => {}
    }
    blocks.extend(time(drawing));
    col()
        .key(READER_TEXT_KEY)
        .w_full()
        .py(READER_PAD_PT.0)
        .px(READER_PAD_PT.1)
        .gap(READER_GAP_PT)
        .selection_group(true)
        .selection_color(look.palette.text_selection)
        .children(blocks)
}

/// The author's line: a post's picture, name and handle; a community's mark, name and
/// author; an issue's state and number; else the card's author by name.
fn author<S: TimelineHost>(drawing: &Drawing<'_>) -> Option<El> {
    let card = drawing.card;
    let look = drawing.look;
    let details = &card.details;
    let picture = || author_picture(card, drawing.at, READER_AUTHOR_PT, drawing.style, look);
    let head = match card.kind {
        CardKind::Post if details.author_name.is_some() || details.author_handle.is_some() => {
            Head {
                lead: picture(),
                name: details.author_name.clone(),
                detail: details.author_handle.clone(),
                provider: None,
            }
        }
        CardKind::CommunityPost if details.community.is_some() => Head {
            lead: picture(),
            name: details.community.clone(),
            detail: card.author.as_deref().map(strings::card_by),
            provider: None,
        },
        CardKind::Issue | CardKind::PullRequest => Head {
            lead: details.state.map(|state| state_pill(state, look)),
            name: None,
            detail: code::reference(card),
            provider: None,
        },
        _ => Head {
            lead: None,
            name: Some(card.author.clone()?),
            detail: None,
            provider: None,
        },
    };
    Some(head_row(head, look))
}

/// The title the preview shows: every kind's but a post's with an author, whose text is
/// its content (§4.1); a repository's "owner/name".
fn title_of(card: &LinkCard) -> Option<&str> {
    let details = &card.details;
    match card.kind {
        CardKind::Post if details.author_name.is_some() || details.author_handle.is_some() => None,
        CardKind::Repository => details.repository.as_deref().or(card.title.as_deref()),
        _ => card.title.as_deref(),
    }
}

/// Every picture, else a provider player's poster, else the card's own picture or clip (a
/// provider video off the allowlist shows its poster with Open in browser, as in pins).
fn pictures<S: TimelineHost>(drawing: &Drawing<'_>, row_at: MediaAt) -> Option<El> {
    let card = drawing.card;
    if card.video.is_none()
        && let Some(album) = all_pictures::<S>(
            drawing.at,
            card,
            drawing.bounds,
            drawing.style,
            drawing.look,
        )
    {
        return Some(album);
    }
    if is_provider_video(drawing.preview)
        && let Some(poster) = poster::<S>(drawing, row_at)
    {
        return Some(poster);
    }
    drawing.picture::<S>()
}

/// A provider video's poster, with the provider's chip and a play disc that plays in the
/// card's row, asking first as there (§15.3): the row stays in view beside the preview, and
/// one player is kept per card. A track offers no preview (`more`), so it has none here.
fn poster<S: TimelineHost>(drawing: &Drawing<'_>, row_at: MediaAt) -> Option<El> {
    let look = drawing.look;
    let (key, _) = player_of(row_at, drawing.preview)?;
    let boxed = papo_sdk_ui::card_box(drawing.card, drawing.bounds)?;
    let shown = super::view::shown_picture(drawing.at, drawing.preview);
    let base = single_box(boxed, look);
    let mut cell = if shown.key.is_some() {
        crate::message_media::received::picture_cell::<S>(
            base,
            drawing.at,
            &shown,
            papo_sdk_ui::MediaFit::Fill,
            0,
            drawing.style,
            look,
        )
    } else {
        base.fill(look.palette.surface_hover).role("img")
    };
    let provider = provider_of(drawing.preview);
    cell = cell
        .child(provider_chip(&provider, drawing.rule, look))
        .child(play_disc::<S>(
            row_at,
            key,
            drawing.style.players.loadable,
            look,
        ));
    Some(cell.child(inner_edge(look)))
}

/// The poster's play disc: it plays the card's player in its row, or opens the page where
/// players cannot load.
fn play_disc<S: TimelineHost>(
    row_at: MediaAt,
    key: crate::provider_players::PlayerKey,
    loadable: bool,
    look: &Look,
) -> El {
    let (label, event) = if loadable {
        (strings::embed_play(), PlayerEvent::Play)
    } else {
        (strings::embed_open_browser(), PlayerEvent::OpenInBrowser)
    };
    let disc = el()
        .key("quick-preview-play")
        .size(VIDEO_PLAY_PT, VIDEO_PLAY_PT)
        .radius(VIDEO_PLAY_PT / 2.0)
        .center()
        .fill(Color::BLACK.alpha(VIDEO_PLAY_ALPHA))
        .hover(Color::BLACK.alpha(PROVIDER_PLAY_HOVER_ALPHA))
        .role("button")
        .focusable(true)
        .label(label)
        .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
        .on_press(move |host: &mut S, tx: &mut Tx| {
            host.player_event(row_at, key, event, tx);
        })
        .child(icon(&PLAY, VIDEO_PLAY_ICON_PT).color(Color::WHITE));
    el().pin(Some(0.0), Some(0.0), Some(0.0), Some(0.0))
        .center()
        .child(disc)
}

/// When the card's page was published, else when it last changed, in `type.caption`.
fn time(drawing: &Drawing<'_>) -> Option<El> {
    let details = &drawing.card.details;
    let words = details
        .published_at
        .as_deref()
        .and_then(|instant| dates::published(instant, drawing.style))
        .or_else(|| {
            details
                .updated_at
                .as_deref()
                .and_then(|instant| dates::updated(instant, drawing.style))
        })?;
    Some(
        text(words)
            .font(drawing.look.font(TYPE_CAPTION))
            .color(drawing.look.palette.text_muted)
            .selectable(true),
    )
}

/// The place of the card at `row_at` on Quick Preview's surface.
pub(crate) fn reader_at(row_at: MediaAt) -> MediaAt {
    MediaAt {
        surface: MediaSurface::Reader,
        ..row_at
    }
}
