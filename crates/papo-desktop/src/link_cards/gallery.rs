//! A card's pictures (`papo-link-cards-design.md` §3.2, §4.1, §4.2): a post's album, as
//! §14.4 lays out a message's (two side by side, three as one tall and two stacked, four as
//! two by two, more with "+N"), in the Embed size box; a community post's first picture with
//! "1 of {n}" at its top right; and in Quick Preview every picture, in albums of up to four.
//! Each cell keeps its own media place (`super::gallery_position`), so a press opens the
//! viewer at that picture and the viewer, Save and Copy image reach it as an attachment's.
//! Pure.

use papo_sdk::MediaSource;
use papo_sdk_ui::{
    ALBUM_CELLS, AlbumLayout, AttachmentKind, CardPicture, LinkCard, MediaBounds, MediaFit,
    media_box,
};
use rune::{El, col, el};

use super::gallery_position;
use crate::design::{Look, PICTURE_COUNT_INSET_PT};
use crate::media_store::MediaKey;
use crate::message_media::received::{MediaAt, MediaStyle, Shown, picture_cell};
use crate::message_media::{album, badge, inner_edge, single_box};
use crate::strings;
use crate::timeline::TimelineHost;

/// The pictures a card's row shows: a post's album, a community post's first picture; none
/// for a card without a gallery (its single picture is the card's own, `view`'s).
pub(crate) fn row_pictures<S: TimelineHost>(
    at: MediaAt,
    card: &LinkCard,
    bounds: MediaBounds,
    style: &MediaStyle,
    look: &Look,
) -> Option<El> {
    let shown = card.row_picture_count();
    if shown == 0 {
        return None;
    }
    let total = card.pictures.len();
    if let Some(layout) = card.row_album() {
        return Some(album_of::<S>(at, card, 0, layout, bounds, style, look));
    }
    // One picture: a post's only one, or a community post's first, counting the others.
    let mut cell = single::<S>(at, card, 0, bounds, style, look);
    if total > shown {
        cell = cell.child(
            el().pin(
                None,
                Some(PICTURE_COUNT_INSET_PT),
                Some(PICTURE_COUNT_INSET_PT),
                None,
            )
            .child(badge(strings::card_one_of(total), look)),
        );
    }
    Some(cell)
}

/// Every picture of a card for Quick Preview: albums of up to four, one under the other, so
/// none is hidden behind "+N".
pub(crate) fn all_pictures<S: TimelineHost>(
    at: MediaAt,
    card: &LinkCard,
    bounds: MediaBounds,
    style: &MediaStyle,
    look: &Look,
) -> Option<El> {
    let total = card.pictures.len();
    if total == 0 {
        return None;
    }
    let mut pictures = col().w_full().gap(papo_sdk_ui::ALBUM_GAP_PT);
    for first in (0..total).step_by(ALBUM_CELLS) {
        let count = (total - first).min(ALBUM_CELLS);
        pictures = pictures.child(match AlbumLayout::for_count(count) {
            Some(layout) => album_of::<S>(at, card, first, layout, bounds, style, look),
            None => single::<S>(at, card, first, bounds, style, look),
        });
    }
    Some(pictures)
}

/// The album of `layout` from picture `first` on, its last cell counting the pictures after
/// it.
fn album_of<S: TimelineHost>(
    at: MediaAt,
    card: &LinkCard,
    first: usize,
    layout: AlbumLayout,
    bounds: MediaBounds,
    style: &MediaStyle,
    look: &Look,
) -> El {
    let shown = layout.shown();
    let cells = (first..first + shown)
        .map(|index| {
            let more = if index + 1 == first + shown {
                layout.more()
            } else {
                0
            };
            cell::<S>(at, card, index, el(), more, style, look)
        })
        .collect();
    album(
        layout,
        layout.album_box(bounds),
        cells,
        shown + layout.more(),
        look,
    )
    .label(strings::card_pictures(shown + layout.more()))
}

/// The card's one gallery picture as its portrait tile (§4.8), in `base`.
pub(crate) fn tile_cell<S: TimelineHost>(
    at: MediaAt,
    card: &LinkCard,
    base: El,
    style: &MediaStyle,
    look: &Look,
) -> El {
    cell::<S>(at, card, 0, base, 0, style, look).child(inner_edge(look))
}

/// Picture `index` alone, in its own shape's box.
fn single<S: TimelineHost>(
    at: MediaAt,
    card: &LinkCard,
    index: usize,
    bounds: MediaBounds,
    style: &MediaStyle,
    look: &Look,
) -> El {
    let size = card.pictures[index].size;
    let base = single_box(media_box(size, bounds), look);
    cell::<S>(at, card, index, base, 0, style, look).child(inner_edge(look))
}

/// Picture `index`'s cell in `base`, at its own media place, spoken with its place and its
/// text alternative.
fn cell<S: TimelineHost>(
    at: MediaAt,
    card: &LinkCard,
    index: usize,
    base: El,
    more: usize,
    style: &MediaStyle,
    look: &Look,
) -> El {
    let picture = &card.pictures[index];
    let place = MediaAt {
        index: gallery_position(at.index, index),
        ..at
    };
    let shown = Shown {
        key: gallery_key(at, picture),
        gif: picture.kind == AttachmentKind::Gif,
        hidden: false,
        label: spoken(picture, index, card.pictures.len()),
    };
    picture_cell::<S>(base, place, &shown, MediaFit::Fill, more, style, look)
}

/// A gallery picture's key in the media store.
fn gallery_key(at: MediaAt, picture: &CardPicture) -> Option<MediaKey> {
    match picture.source {
        MediaSource::EmbedPicture { embed, picture } => {
            Some(MediaKey::gallery(at.account, embed, picture))
        }
        _ => None,
    }
}

/// "Picture 1 of 2: before. Open in the viewer".
fn spoken(picture: &CardPicture, index: usize, total: usize) -> String {
    match &picture.alt_text {
        Some(alt) => strings::preview_picture_alt(index + 1, total, alt),
        None => strings::preview_picture(index + 1, total),
    }
}
