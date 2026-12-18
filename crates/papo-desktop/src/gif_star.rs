//! A GIF's star (`docs/design.md` §16.4): a 24 pt disc of the picker's glass with a 14 pt
//! `star`, empty in `text.secondary`, filled in the accent on a favorite (§13: the thing is
//! on). Its hover is a glass tint and its icon turns `text.primary`; it is never `danger`:
//! nothing asks and nothing is lost. Also which of a message's GIFs take one (any GIF: a GIPHY
//! link's, an uploaded `.gif`, a relayed GIF picture), and the star on a conversation GIF. What a
//! press does is the shell's; what is a favorite is `favorite_gifs`'.

use papo_sdk::{Message, OwnedGifSource, Uuid};
use rune::{Anim, El, Transition, Tx, el, icon, row};

use crate::design::{Look, Surfaces};
use crate::favorite_gifs::{FavoriteGif, FavoriteGifs};
use crate::icons::{STAR, STAR_FILLED};
use crate::message_media::received::{
    MediaAt, MediaHost, MediaStyle, MediaSurface, media_element_key,
};
use crate::strings;
use crate::tooltip::Tooltipped;

/// The disc's side, in points.
const DISC_PT: f32 = 24.0;
/// The star's size, in points.
const STAR_PT: f32 = 14.0;

/// How a star stands on its GIF.
#[derive(Clone, Copy)]
pub(crate) struct StarPlace {
    /// Its GIF is a favorite: the star is filled.
    pub(crate) favorite: bool,
    /// How far in from the GIF's top-right corner, in points.
    pub(crate) inset_pt: f32,
    /// Shown at rest too; else only while its GIF's hover group is lit (pointed at, or focus
    /// inside it).
    pub(crate) always: bool,
}

/// The star over a GIF, pressed with `press` on the host `S` that draws it.
pub(crate) fn star<S: crate::tooltip::TooltipHost>(
    key: String,
    place: StarPlace,
    press: impl Fn(&mut S, &mut Tx) + 'static,
    look: &Look,
) -> El {
    let (shape, ink) = if place.favorite {
        (&STAR_FILLED, look.palette.accent)
    } else {
        (&STAR, look.palette.text_secondary)
    };
    let hover_ink = if place.favorite {
        look.palette.accent
    } else {
        look.palette.text_primary
    };
    let label = if place.favorite {
        strings::fav_remove()
    } else {
        strings::fav_add()
    };
    let disc = row()
        .size(DISC_PT, DISC_PT)
        .center()
        .radius(DISC_PT / 2.0)
        .pill_surface(look)
        .role("button")
        .label(label)
        .tooltip::<S>(key, label, &[])
        // Not a Tab stop (S and Ctrl+D are the keyboard's way), and a press leaves the keyboard
        // where it was: the picker's search keeps its typing.
        .preserve_focus_on_press(true)
        .hover(look.on_pill(look.palette.surface_pill_hover))
        .hover_group()
        .on_press(press)
        .child(icon(shape, STAR_PT).color(ink).group_color(hover_ink));
    // Its own wrapper takes the GIF's group: the disc is a group of its own, for its icon.
    let mut holder = el()
        .pin(None, Some(place.inset_pt), Some(place.inset_pt), None)
        .transition(Transition::identity())
        .child(disc);
    if !place.always {
        // At rest nothing shows; it comes and goes at once, as the hover bar does.
        holder = holder.group_opacity(0.0, 1.0);
    }
    holder
}

/// Where in a message a GIF that takes a star is: its first, an attachment, or the picture of
/// an embed.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum GifAt {
    /// The message's first GIF, in the order it draws them (S, the message menu).
    First,
    /// Attachment `0`.
    Attachment(Uuid),
    /// The picture of embed `0`.
    Embed(Uuid),
}

/// `message`'s GIF at `at`, when it takes a star: a GIPHY link's by GIPHY's ID, any other GIF as
/// a copy the account may keep (`papo_sdk_ui::owned_gif_candidates`).
pub(crate) fn gif_at(message: &Message, at: GifAt) -> Option<FavoriteGif> {
    match at {
        GifAt::First => message_gifs(message).into_iter().next(),
        GifAt::Attachment(id) => papo_sdk_ui::owned_gif_candidates(message)
            .into_iter()
            .find(|candidate| candidate.source == OwnedGifSource::Attachment(id))
            .map(FavoriteGif::Candidate),
        GifAt::Embed(embed) => {
            let wire = message
                .embeds
                .as_deref()?
                .iter()
                .find(|wire| embed_id(wire) == Some(embed))?;
            if let Some(gif) = papo_sdk_ui::favorite_gif_of(wire) {
                return Some(FavoriteGif::Provider(gif));
            }
            papo_sdk_ui::owned_gif_candidates(message)
                .into_iter()
                .find(|candidate| embed_of(&candidate.source) == Some(embed))
                .map(FavoriteGif::Candidate)
        }
    }
}

/// Each of `message`'s GIFs that takes a star, in the order it draws them: its attachments,
/// then its embeds' pictures.
pub(crate) fn message_gifs(message: &Message) -> Vec<FavoriteGif> {
    // Most messages hold neither: their rows ask this every view.
    let attached = message
        .attachments
        .as_deref()
        .is_some_and(|all| !all.is_empty());
    let embedded = message.embeds.as_deref().is_some_and(|all| !all.is_empty());
    if !attached && !embedded {
        return Vec::new();
    }
    let candidates = papo_sdk_ui::owned_gif_candidates(message);
    // Only provider GIFs need interleaving with the already ordered candidates.
    if !message
        .embeds
        .iter()
        .flatten()
        .any(|wire| wire.fetch_method.as_deref() == Some("gif"))
    {
        return candidates.into_iter().map(FavoriteGif::Candidate).collect();
    }
    let attachments = candidates
        .iter()
        .filter(|candidate| matches!(candidate.source, OwnedGifSource::Attachment(_)))
        .cloned()
        .map(FavoriteGif::Candidate);
    let embeds = papo_sdk_ui::embeds_in_link_order(message)
        .into_iter()
        .filter_map(|wire| {
            if let Some(gif) = papo_sdk_ui::favorite_gif_of(wire) {
                return Some(FavoriteGif::Provider(gif));
            }
            let embed = embed_id(wire)?;
            candidates
                .iter()
                .find(|candidate| embed_of(&candidate.source) == Some(embed))
                .cloned()
                .map(FavoriteGif::Candidate)
        });
    attachments.chain(embeds).collect()
}

/// An embed's ID, when it parses.
fn embed_id(wire: &papo_sdk::Embed) -> Option<Uuid> {
    wire.id.as_deref().and_then(|id| Uuid::parse_str(id).ok())
}

/// The embed a candidate's picture comes from, if it is a relayed one.
fn embed_of(source: &OwnedGifSource) -> Option<Uuid> {
    match source {
        OwnedGifSource::EmbedImage { embed, .. } => Some(*embed),
        OwnedGifSource::Attachment(_) => None,
    }
}

/// Which of `message`'s GIFs are among `favorites`, in order: what its stars' fill draws from.
pub(crate) fn starred(message: &Message, favorites: &FavoriteGifs) -> Vec<bool> {
    message_gifs(message)
        .iter()
        .map(|gif| favorites.is_favorite(gif))
        .collect()
}

/// `cell`, the conversation's picture of `gif` at `at`, with its star when it takes one: shown
/// while the GIF is pointed at or focus is in it, 6 pt in from its top-right corner. Pins,
/// search and a confirmation draw none.
pub(crate) fn with_star<S: MediaHost>(
    cell: El,
    at: MediaAt,
    gif: Option<&FavoriteGif>,
    style: &MediaStyle,
    look: &Look,
) -> El {
    let starred = style.interactive && style.surface == MediaSurface::Timeline;
    let Some(gif) = gif.filter(|_| starred) else {
        return cell;
    };
    let place = StarPlace {
        favorite: style.favorite_gifs.is_favorite(gif),
        inset_pt: 6.0,
        always: false,
    };
    // S on the message reaches it from the keyboard: the star needn't be a Tab stop.
    let disc = star::<S>(
        format!("{}-star", media_element_key(at)),
        place,
        move |host: &mut S, tx| host.gif_star_pressed(at, tx),
        look,
    );
    cell.hover_group()
        .hover_motion(Anim::INSTANT, Anim::INSTANT)
        .child(disc)
}
