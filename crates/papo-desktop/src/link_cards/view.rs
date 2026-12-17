//! Timeline cards and bare media. Text and gallery gestures have separate targets.

use papo_sdk::Message;
use papo_sdk_ui::{
    AttachmentKind, CardVideo, LinkCard, LinkPreview, MediaBounds, MediaFit, card_box, media_box,
};
use rune::{Color, El, Link, LinkPaint, Span, col, el, icon, rich, row, text};

pub(crate) use super::fields::fields;
use super::player::{self, PlayerBox};
use super::provider_marks::provider_chip;
use super::words;
use super::{
    CardPress, attachment_count, clip_of, is_provider_video, name_of, player_of, provider_of,
};
use crate::design::{
    CARD_RULE_PT, FOCUS_RING_PT, LINK_UNDERLINE_ALPHA, Look, MESSAGE_BLOCK_GAP,
    PROVIDER_PLAY_HOVER_ALPHA, RADIUS_CARD, TYPE_BODY_STRONG, VIDEO_PLAY_ALPHA, VIDEO_PLAY_ICON_PT,
    VIDEO_PLAY_PT, card_rule, srgb8,
};
use crate::icons::PLAY;
use crate::message_media::received::{MediaAt, MediaStyle, MediaSurface, Shown, picture_cell};
use crate::message_media::video::{self, VideoCell};
use crate::message_media::{inner_edge, single_box};
use crate::playback::PlaybackFailure;
use crate::strings;
use crate::timeline::TimelineHost;
use crate::timeline::content::Press;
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

/// One card.
fn card_view<S: TimelineHost>(
    at: MediaAt,
    preview: &LinkPreview,
    card: &LinkCard,
    style: &MediaStyle,
    lead_gap_pt: f32,
    look: &Look,
) -> El {
    let key = crate::timeline::TimelineKey {
        account: at.account,
        channel: at.channel,
    };
    let message = at.message;
    let mut rule = card.colour.map_or(look.palette.line_strong, |channels| {
        card_rule(srgb8(channels), &look.palette)
    });
    if let Some((_, color)) = words::status(card, look) {
        rule = card_rule(color, &look.palette);
    }
    let mut parts = col()
        .grow(1.0)
        .min_w(0.0)
        .gap(look.space(MESSAGE_BLOCK_GAP));
    if card.track.is_none()
        && let Some(line) = words::attribution(card, rule, at, style, look)
    {
        parts = parts.child(line);
    }
    // The card's picture box bounds: the card is as wide as Embed size.
    let bounds = super::picture_bounds(card, style.embed_bounds, lead_gap_pt);
    // A provider's track in the conversation: its cover row, then its strip (§15.4), in
    // place of the title, description, fields and picture.
    let track = player_of(at, preview)
        .filter(|(_, player)| card.track.as_ref() == Some(*player))
        .filter(|_| style.interactive && style.surface == MediaSurface::Timeline);
    if let Some((player_key, player)) = track {
        parts = parts.child(super::track::track::<S>(
            &super::track::TrackCard {
                at,
                preview,
                card,
                key: player_key,
                player,
                bounds,
                chip_tile: rule,
            },
            style,
            look,
        ));
    } else {
        if card.kind == papo_sdk_ui::CardKind::Video {
            parts = parts.children(picture::<S>(at, preview, card, bounds, style, rule, look));
        }
        if let Some(title) = words::headline(card) {
            parts = parts.child(title_text::<S>(
                key,
                message,
                card,
                title,
                style.interactive,
                look,
            ));
        }
        if card.details.quote.is_none() && !card.fields.is_empty() {
            parts = parts.child(fields(
                card,
                !card.opens_preview() && style.interactive,
                look,
            ));
        }
    }
    if card.track.is_some() {
        parts = parts.children(words::attribution(card, rule, at, style, look));
    }
    parts = parts.children(card_body::<S>(at, preview, card, bounds, style, rule, look));
    let provider = provider_of(preview);
    let label = match &card.title {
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
        .child(el().w(CARD_RULE_PT).fill(rule).a11y_hidden())
        .child(parts);
    if style.interactive {
        built = built.on_secondary_press(move |host: &mut S, press, tx| {
            host.card_pressed(at, CardPress::Menu([press.x, press.y]), tx);
        });
    }
    built
}

/// Keep the row's gap between children even when a part is absent.
fn card_body<S: TimelineHost>(
    at: MediaAt,
    preview: &LinkPreview,
    card: &LinkCard,
    bounds: MediaBounds,
    style: &MediaStyle,
    rule: Color,
    look: &Look,
) -> Vec<El> {
    let mut parts = Vec::new();
    if card.description.is_some() || card.details.quote.is_some() || card.can_preview(false, false)
    {
        parts.push(words::row_body::<S>(
            card,
            at,
            bounds.max_width_pt,
            style.interactive,
            look,
        ));
    }
    if card.details.media_from_quote {
        parts.extend(words::quotation::<S>(
            card,
            at,
            false,
            style.interactive,
            look,
        ));
    }
    if !(card.track.is_some() && style.interactive && style.surface == MediaSurface::Timeline)
        && card.kind != papo_sdk_ui::CardKind::Video
    {
        if card.row_picture_count() > 0 {
            parts.push(super::gallery::photos::<S>(
                at, card, bounds, false, style, look,
            ));
        } else {
            parts.extend(picture::<S>(at, preview, card, bounds, style, rule, look));
        }
    }
    if !card.details.media_from_quote {
        parts.extend(words::quotation::<S>(
            card,
            at,
            false,
            style.interactive,
            look,
        ));
    }
    parts.extend(words::footer(card, look));
    parts
}

/// The title, which is the link: underlined at 40 % under the pointer or the keyboard, opened
/// by §9's link rules. Without a safe page it is plain text.
pub(super) fn title_text<S: TimelineHost>(
    key: crate::timeline::TimelineKey,
    message: papo_sdk::Uuid,
    card: &LinkCard,
    title: &str,
    interactive: bool,
    look: &Look,
) -> El {
    let ink = look.palette.text_primary;
    // Inside a confirmation the message only shows: no link opens there.
    let Some(page) = card.page.as_ref().filter(|_| interactive) else {
        return text(title.to_owned())
            .selectable(interactive && !card.opens_preview())
            .font(look.font(TYPE_BODY_STRONG))
            .color(ink)
            .w_full();
    };
    let whole = LinkPaint::new().underline(ink.alpha(LINK_UNDERLINE_ALPHA));
    let address = page.address.clone();
    rich(title.to_owned(), vec![Span::new(0, title.len()).color(ink)])
        .font(look.font(TYPE_BODY_STRONG))
        .color(ink)
        .w_full()
        .selectable(!card.opens_preview())
        .link(
            Link::new(0..title.len(), Press::Url(address.clone()).id())
                .hover(whole)
                .focused(whole)
                .help(address),
        )
        .on_link(move |host: &mut S, id: &str, tx| {
            if let Some(press) = Press::parse(id) {
                host.content_pressed(key, message, press, tx);
            }
        })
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
fn picture<S: TimelineHost>(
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
