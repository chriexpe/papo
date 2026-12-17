//! A message's link previews, drawn (`docs/design.md` §15.1, §15.3; by kind,
//! `papo-link-cards-design.md` §4): a card is the 2 pt rule and its kind's parts. A kind this
//! client does not draw (and every card from an older server) is today's card: the provider
//! line with its letter tile, the title as the link, the description, the fields, the picture
//! or a provider video's poster, the footer. A video and an article are that card rearranged
//! here; a post, a community post, a repository, an issue and a track have modules of their
//! own. A link to a bare GIF is media at Image size with its badge. Card text is not
//! selectable: the link is already in the message's text, and Quick Preview holds the
//! selectable copy. Pure.

use papo_sdk::Message;
use papo_sdk_ui::{
    AttachmentKind, CardKind, CardVideo, LinkCard, LinkPreview, MediaBounds, MediaFit, card_box,
    media_box,
};
use rune::{Color, El, col, el, icon, row, text};

use super::drawing::{Drawing, fields, rule_of};
use super::player::{self, PlayerBox};
use super::provider_marks::{named_line, provider_chip, provider_line};
use super::{
    CardPress, attachment_count, clip_of, is_provider_video, name_of, player_of, provider_of,
};
use crate::design::{
    CARD_RULE_PT, FOCUS_RING_PT, Look, MESSAGE_BLOCK_GAP, PROVIDER_PLAY_HOVER_ALPHA, RADIUS_CARD,
    TYPE_BODY_STRONG, TYPE_SMALL, TYPE_TITLE, VIDEO_PLAY_ALPHA, VIDEO_PLAY_ICON_PT, VIDEO_PLAY_PT,
};
use crate::icons::PLAY;
use crate::message_media::received::{MediaAt, MediaStyle, MediaSurface, Shown, picture_cell};
use crate::message_media::video::{self, VideoCell};
use crate::message_media::{inner_edge, single_box};
use crate::playback::PlaybackFailure;
use crate::strings;
use crate::timeline::TimelineHost;
use crate::video_store::Reading;

/// `message`'s previews at `at` (the message's place; each preview's follows its
/// attachments), one under the other at the parent's gap; none when it draws none.
/// `lead_gap_pt` is the density's lead gap, between a card's rule and its parts.
pub(crate) fn previews<S: TimelineHost>(
    at: MediaAt,
    message: &Message,
    style: &MediaStyle,
    lead_gap_pt: f32,
    look: &Look,
) -> Option<El> {
    let previews = super::previews(message, style.previews);
    if previews.is_empty() {
        return None;
    }
    let first = attachment_count(message);
    let mut block = col().w_full().gap(look.space(MESSAGE_BLOCK_GAP));
    for (place, preview) in previews.iter().enumerate() {
        let at = MediaAt {
            index: first + place,
            ..at
        };
        block = block.child(match preview {
            LinkPreview::Card(card) => card_view::<S>(at, preview, card, style, lead_gap_pt, look),
            LinkPreview::Media(media) => {
                let boxed = media_box(media.picture.size, style.bounds);
                let shown = shown_picture(at, preview);
                let cell = picture_cell::<S>(
                    single_box(boxed, look),
                    at,
                    &shown,
                    boxed.fit,
                    0,
                    style,
                    look,
                )
                .child(inner_edge(look));
                let gif =
                    crate::gif_star::gif_at(message, crate::gif_star::GifAt::Embed(media.embed));
                crate::gif_star::with_star::<S>(cell, at, gif.as_ref(), style, look)
            }
        });
    }
    Some(block)
}

/// The element key of the card at `at`: menus open beside it.
pub(crate) fn card_key(at: MediaAt) -> String {
    format!(
        "{}-card",
        crate::message_media::received::media_element_key(at)
    )
}

/// One card: the rule, then its kind's parts (`papo-link-cards-design.md` §4); a kind this
/// client does not draw is today's card, unchanged (§15.1).
fn card_view<S: TimelineHost>(
    at: MediaAt,
    preview: &LinkPreview,
    card: &LinkCard,
    style: &MediaStyle,
    lead_gap_pt: f32,
    look: &Look,
) -> El {
    let drawing = Drawing {
        at,
        preview,
        card,
        // The card's picture box bounds: the card is as wide as Embed size.
        bounds: super::picture_bounds(card, style.embed_bounds, lead_gap_pt),
        rule: rule_of(card, look),
        style,
        look,
    };
    // A provider's track in the conversation: its bar, then its strip (§15.4, §4.6).
    let track = player_of(at, preview)
        .filter(|(_, player)| card.track.as_ref() == Some(*player))
        .filter(|_| style.interactive && style.surface == MediaSurface::Timeline);
    let parts = if let Some((player_key, player)) = track {
        super::track::parts::<S>(&drawing, player_key, player)
    } else {
        match card.kind {
            CardKind::Post => super::posts::post::<S>(&drawing),
            CardKind::CommunityPost => super::posts::community::<S>(&drawing),
            CardKind::Repository => super::code::repository::<S>(&drawing),
            CardKind::Issue | CardKind::PullRequest => super::code::issue::<S>(&drawing),
            CardKind::Video => video::<S>(&drawing),
            CardKind::Article => article::<S>(&drawing),
            _ => generic::<S>(&drawing),
        }
    };
    let provider = provider_of(preview);
    let subject = card.title.as_ref().or(card.details.author_name.as_ref());
    let label = match subject {
        Some(title) => strings::embed_card_label(&provider, title),
        None => strings::embed_card_label_untitled(&provider),
    };
    let mut built = row()
        .key(card_key(at))
        .w_full()
        .max_w(style.embed_bounds.max_width_pt)
        .gap(lead_gap_pt)
        .items_stretch()
        .role("group")
        .label(label)
        .child(el().w(CARD_RULE_PT).fill(drawing.rule).a11y_hidden())
        .child(
            col()
                .grow(1.0)
                .min_w(0.0)
                .gap(look.space(MESSAGE_BLOCK_GAP))
                .children(parts),
        );
    if style.interactive {
        built = built.on_secondary_press(move |host: &mut S, press, tx| {
            host.card_pressed(at, CardPress::Menu([press.x, press.y]), tx);
        });
    }
    built
}

/// Today's card (§15.1): the provider line (only the author's name over a provider's poster,
/// whose chip names the provider), the title, two lines of description (and Read more when
/// they cut it), the fields, the picture or poster, the footer.
fn generic<S: TimelineHost>(drawing: &Drawing<'_>) -> Vec<El> {
    let card = drawing.card;
    let look = drawing.look;
    let mut parts = Vec::new();
    if is_provider_video(drawing.preview) {
        // The chip on the poster names the provider, so the line names only the author.
        parts.extend(card.author.clone().map(|author| muted_line(author, look)));
    } else {
        parts.extend(provider_line(card, drawing.rule, look));
    }
    if let Some(title) = &card.title {
        parts.push(drawing.title::<S>(title, TYPE_BODY_STRONG));
    }
    parts.extend(drawing.body(look.palette.text_secondary));
    parts.extend(drawing.read_more::<S>());
    if !card.fields.is_empty() {
        parts.push(fields(card, false, look));
    }
    parts.extend(drawing.picture::<S>());
    parts.extend(drawing.footer(card.footer.clone()));
    parts
}

/// A video (§4.5): its poster as §15.3 draws it, then the title at 600, the channel's name in
/// `text.muted`, and its two lines of description (Read more when they are cut), as today's
/// card has them.
fn video<S: TimelineHost>(drawing: &Drawing<'_>) -> Vec<El> {
    let card = drawing.card;
    let look = drawing.look;
    let mut parts = Vec::new();
    parts.extend(drawing.picture::<S>());
    if let Some(title) = &card.title {
        parts.push(drawing.title::<S>(title, TYPE_BODY_STRONG));
    }
    parts.extend(card.author.clone().map(|channel| muted_line(channel, look)));
    parts.extend(drawing.body(look.palette.text_secondary));
    parts.extend(drawing.read_more::<S>());
    parts
}

/// One line of `words` in `type.small`, `text.muted`: a video's channel.
fn muted_line(words: String, look: &Look) -> El {
    text(words)
        .font(look.font(TYPE_SMALL))
        .color(look.palette.text_muted)
        .truncate()
        .w_full()
}

/// An article (§4.7): the provider line with its reading time, the headline a step above
/// body, a three-line excerpt, and as today's card the fields, the lead picture and the
/// footer.
fn article<S: TimelineHost>(drawing: &Drawing<'_>) -> Vec<El> {
    let card = drawing.card;
    let look = drawing.look;
    let mut parts = Vec::new();
    let publication = card.provider.clone().or_else(|| card.author.clone());
    let line = match (publication, card.details.reading_minutes) {
        (Some(name), Some(minutes)) => Some(strings::card_joined(
            &name,
            &strings::card_min_read(minutes),
        )),
        (Some(name), None) => Some(name),
        (None, Some(minutes)) => Some(strings::card_min_read(minutes)),
        (None, None) => None,
    };
    parts.extend(line.map(|words| named_line(words, drawing.rule, look)));
    if let Some(title) = &card.title {
        parts.push(drawing.title::<S>(title, TYPE_TITLE));
    }
    parts.extend(drawing.body(look.palette.text_secondary));
    parts.extend(drawing.read_more::<S>());
    if !card.fields.is_empty() {
        parts.push(fields(card, false, look));
    }
    parts.extend(drawing.picture::<S>());
    parts.extend(drawing.footer(card.footer.clone()));
    parts
}

/// A preview's picture as a picture cell shows it.
pub(crate) fn shown_picture(at: MediaAt, preview: &LinkPreview) -> Shown {
    let gif = super::picture_of(preview).is_some_and(|picture| picture.kind == AttachmentKind::Gif);
    let label = if gif {
        strings::media_gif().to_owned()
    } else {
        strings::media_image(&name_of(preview))
    };
    Shown {
        key: super::picture_key(at.account, preview).map(|(key, _)| key),
        gif,
        hidden: false,
        label,
    }
}

/// The card's picture, a relayed clip, or a provider video's poster, in its reserved box.
pub(super) fn picture<S: TimelineHost>(
    at: MediaAt,
    preview: &LinkPreview,
    card: &LinkCard,
    bounds: MediaBounds,
    style: &MediaStyle,
    chip_tile: Color,
    look: &Look,
) -> Option<El> {
    let boxed = card_box(card, bounds)?;
    let base = single_box(boxed, look);
    if let Some((key, CardVideo::Clip { .. })) = clip_of(at.account, preview) {
        let gone = style
            .videos
            .get(key)
            .is_some_and(|shown| shown.reading == Reading::Failed(PlaybackFailure::Gone));
        if gone {
            return Some(super::refused::refused_clip::<S>(
                base, at, preview, style, look,
            ));
        }
        let cell = VideoCell {
            at,
            key,
            fit: boxed.fit,
            hidden: false,
        };
        let video = video::single::<S>(base, boxed.width_pt, &cell, style, look);
        return Some(video.child(inner_edge(look)));
    }
    let shown = shown_picture(at, preview);
    let mut cell = if shown.key.is_some() {
        picture_cell::<S>(base, at, &shown, MediaFit::Fill, 0, style, look)
    } else {
        // A provider video without a relayed poster: its box, the chip and the disc only.
        base.fill(look.palette.surface_hover).role("img")
    };
    if is_provider_video(preview) {
        let provider = provider_of(preview);
        let label = match &card.title {
            Some(title) => strings::embed_poster_label(&provider, title),
            None => strings::embed_poster_label_untitled(&provider),
        };
        cell = cell.label(label);
        let chip = provider_chip(&provider, chip_tile, look);
        let plays = style.interactive && style.surface == MediaSurface::Timeline;
        if let Some((key, descriptor)) = player_of(at, preview).filter(|_| plays) {
            // Enter and Space belong to the ask, so its layers sit beside the poster.
            // The player draws its own edge around the media, excluding its controls.
            return Some(player::player::<S>(
                el().size(boxed.width_pt, boxed.height_pt)
                    .radius(look.radius(RADIUS_CARD))
                    .clip_rounded(look.radius(RADIUS_CARD)),
                cell,
                chip,
                &PlayerBox {
                    at,
                    key,
                    provider: descriptor.provider.name(),
                    title: card.title.as_deref(),
                    players: &style.players,
                },
                look,
            ));
        }
        // Pins, search and confirmations never play (§15.1), and a provider off the
        // allowlist has no player: the page opens in the browser.
        cell = cell.child(chip).child(open_disc::<S>(at, style, look));
    }
    Some(cell.child(inner_edge(look)))
}

/// The play disc of a poster that never plays here: it opens the page in the browser, by §9's
/// link rules, and says so.
fn open_disc<S: TimelineHost>(at: MediaAt, style: &MediaStyle, look: &Look) -> El {
    let mut disc = el()
        .size(VIDEO_PLAY_PT, VIDEO_PLAY_PT)
        .radius(VIDEO_PLAY_PT / 2.0)
        .center()
        .fill(Color::BLACK.alpha(VIDEO_PLAY_ALPHA))
        .child(icon(&PLAY, VIDEO_PLAY_ICON_PT).color(Color::WHITE));
    if style.interactive {
        disc = disc
            .key(format!("{}-open", card_key(at)))
            .role("button")
            .label(strings::embed_open_browser())
            .hover(Color::BLACK.alpha(PROVIDER_PLAY_HOVER_ALPHA))
            .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
            .on_press(move |host: &mut S, tx: &mut rune::Tx| {
                host.card_pressed(at, CardPress::OpenInBrowser, tx);
            });
    } else {
        disc = disc.a11y_hidden();
    }
    el().pin(Some(0.0), Some(0.0), Some(0.0), Some(0.0))
        .center()
        .child(disc)
}
