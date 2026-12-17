//! A provider's track in its card (`docs/design.md` §15.4, as `papo-link-cards-design.md` §4.6
//! amends it): at rest the audio player's shape (§14.5), one bar on `surface.sidebar` with a
//! `line.subtle` edge holding the 56 pt cover, the title (the card's link) and the artist, a
//! thin line with the length in mono, and the 38 pt play disc in `text.primary`; the provider
//! line under it. The bar is the poster of the provider's player, not a player of Papo's own:
//! play asks first, then the strip, 152 pt tall and as wide as Embed size allows, takes the
//! bar's place with the player's states (`player`). Pure.

use papo_sdk_ui::{LinkCard, MediaFit, ProviderPlayer};
use rune::{El, Tx, col, el, row, text};

use super::drawing::Drawing;
use super::player::{self, PlayerBox, PlayerEvent, page_key, poster_press, pressed_by_keys};
use super::provider_marks::{provider_chip, provider_line};
use super::view::shown_picture;
use crate::design::{
    FOCUS_RING_PT, PILL_OUTLINE_PT, PLAYER_COVER_GAP_PT, PLAYER_STRIP_PT, RADIUS_CARD,
    RADIUS_CONTROL, SPACE_MD, TRACK_COVER_PT, TRACK_LINE_PT, TRACK_PAD_PT, TYPE_BODY_STRONG,
    TYPE_CAPTION, TYPE_SMALL,
};
use crate::message_media::audio::play_disc;
use crate::message_media::received::picture_cell;
use crate::provider_players::{Phase, PlayerKey};
use crate::strings;
use crate::timeline::TimelineHost;

/// The track's parts: its bar at rest, else the strip with the player's state; the provider
/// line under either.
pub(super) fn parts<S: TimelineHost>(
    drawing: &Drawing<'_>,
    key: PlayerKey,
    player: &ProviderPlayer,
) -> Vec<El> {
    let state = drawing.style.players.shown.get(&key);
    let at_rest = state.is_none_or(|state| state.phase == Phase::Stopped);
    let shown = if at_rest {
        bar::<S>(drawing, key, player)
    } else {
        strip::<S>(drawing, key, player)
    };
    let mut parts = vec![shown];
    parts.extend(provider_line(drawing.card, drawing.rule, drawing.look));
    parts.extend(drawing.footer(drawing.card.footer.clone()));
    parts
}

/// The bar: the cover, the title and artist over the line and length, the play disc.
fn bar<S: TimelineHost>(drawing: &Drawing<'_>, key: PlayerKey, player: &ProviderPlayer) -> El {
    let card = drawing.card;
    let look = drawing.look;
    let cover = cover::<S>(
        drawing,
        el().size(TRACK_COVER_PT, TRACK_COVER_PT)
            .radius(look.radius(RADIUS_CONTROL))
            .clip_rounded(look.radius(RADIUS_CONTROL)),
    )
    .label(strings::embed_track_label(
        player.provider.name(),
        card.title.as_deref(),
    ))
    // A press anywhere on the cover plays, as the disc does (§15.3).
    .child(poster_press::<S>(
        drawing.at,
        key,
        drawing.style.players.loadable,
    ));
    // The strip takes the bar's place: its box is known before play, so the page opens at
    // the strip's size rather than a video's and Spotify picks its compact layout at once.
    let strip_width = strip_width(drawing);
    row()
        .w_full()
        .items_center()
        .gap(PLAYER_COVER_GAP_PT)
        .padding(TRACK_PAD_PT)
        .pr(PLAYER_COVER_GAP_PT)
        .radius(look.radius(RADIUS_CARD))
        .fill(look.palette.surface_sidebar)
        .border(PILL_OUTLINE_PT, look.palette.line_subtle)
        .on_layout_tx(move |host: &mut S, rect: [f32; 4], tx: &mut Tx| {
            host.player_moved(key, [rect[0], rect[1], strip_width, PLAYER_STRIP_PT]);
            tx.live_only();
        })
        .child(cover)
        .child(words::<S>(drawing, card))
        .child(disc::<S>(drawing, key))
}

/// The title (the card's link) and the artist, over the line and the length.
fn words<S: TimelineHost>(drawing: &Drawing<'_>, card: &LinkCard) -> El {
    let look = drawing.look;
    let mut words = col().grow(1.0).min_w(0.0);
    if let Some(title) = &card.title {
        words = words.child(drawing.title::<S>(title, TYPE_BODY_STRONG).max_lines(1));
    }
    if let Some(artist) = &card.author {
        words = words.child(
            text(artist.clone())
                .font(look.font(TYPE_SMALL))
                .color(look.palette.text_muted)
                .truncate()
                .w_full(),
        );
    }
    let mut line = row()
        .w_full()
        .items_center()
        .gap(look.space(SPACE_MD))
        .child(
            el().grow(1.0)
                .h(TRACK_LINE_PT)
                .radius(TRACK_LINE_PT / 2.0)
                .fill(look.palette.line_strong)
                .a11y_hidden(),
        );
    if let Some(seconds) = card.details.duration_seconds {
        line = line.child(
            text(strings::clock(u64::from(seconds) * 1000))
                .font(look.font(TYPE_CAPTION).mono())
                .color(look.palette.text_muted),
        );
    }
    words.child(line)
}

/// The 38 pt play disc of the audio player (§14.5): it asks to load the provider's player,
/// or opens the page where the player cannot load.
fn disc<S: TimelineHost>(drawing: &Drawing<'_>, key: PlayerKey) -> El {
    let at = drawing.at;
    let (label, event) = if drawing.style.players.loadable {
        (strings::embed_play(), PlayerEvent::Play)
    } else {
        (strings::embed_open_browser(), PlayerEvent::OpenInBrowser)
    };
    let disc = play_disc(false, drawing.look)
        .key(format!("{}-play", page_key(key)))
        .role("button")
        .focusable(true)
        .label(label)
        .focus_ring(
            FOCUS_RING_PT.0,
            FOCUS_RING_PT.1,
            drawing.look.palette.focus_ring,
        )
        .on_press(move |host: &mut S, tx: &mut Tx| host.player_event(at, key, event, tx));
    pressed_by_keys::<S>(disc, at, key, event)
}

/// The strip's width: as wide as Embed size allows, never narrower than the cover.
fn strip_width(drawing: &Drawing<'_>) -> f32 {
    drawing.bounds.max_width_pt.max(TRACK_COVER_PT)
}

/// The strip: the cover filling it under the player's dim, ask, ring, page or failure.
fn strip<S: TimelineHost>(drawing: &Drawing<'_>, key: PlayerKey, player: &ProviderPlayer) -> El {
    let look = drawing.look;
    let width = strip_width(drawing);
    let holder = el()
        .size(width, PLAYER_STRIP_PT)
        .radius(look.radius(RADIUS_CARD))
        .clip_rounded(look.radius(RADIUS_CARD));
    let poster = cover::<S>(drawing, el().size(width, PLAYER_STRIP_PT));
    let provider = player.provider.name();
    player::player::<S>(
        holder,
        poster,
        provider_chip(provider, drawing.rule, look),
        &PlayerBox {
            at: drawing.at,
            key,
            provider,
            title: drawing.card.title.as_deref(),
            players: &drawing.style.players,
        },
        look,
    )
}

/// The cover picture in `base`, cropped to fill it; a plain box when the server relayed none.
fn cover<S: TimelineHost>(drawing: &Drawing<'_>, base: El) -> El {
    let shown = shown_picture(drawing.at, drawing.preview);
    if shown.key.is_some() {
        picture_cell::<S>(
            base,
            drawing.at,
            &shown,
            MediaFit::Fill,
            0,
            drawing.style,
            drawing.look,
        )
    } else {
        base.fill(drawing.look.palette.surface_hover).role("img")
    }
}
