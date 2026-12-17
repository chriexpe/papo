//! Gallery cells keep their own media positions so viewer, copy and save resolve the same photo.

use crate::design::Look;
use crate::media_store::MediaKey;
use crate::message_media::{
    album,
    received::{MediaAt, MediaStyle, Shown, picture_cell},
    single_box,
};
use crate::{strings, timeline::TimelineHost};
use papo_sdk::MediaSource;
use papo_sdk_ui::{AlbumLayout, AttachmentKind, LinkCard, MediaBounds, MediaFit, media_box};
use rune::{El, col, el};

/// Each gallery position has one slot for each possible card in a message.
pub(crate) fn position(card: usize, photo: usize) -> usize {
    card + (photo + 1) * papo_sdk_ui::MAX_PREVIEWS
}

pub(crate) fn photos<S: TimelineHost>(
    at: MediaAt,
    card: &LinkCard,
    bounds: MediaBounds,
    reader: bool,
    style: &MediaStyle,
    look: &Look,
) -> El {
    let mut body = col().w_full().gap(papo_sdk_ui::ALBUM_GAP_PT);
    let total = card.pictures.len();
    let count = if reader {
        total
    } else {
        card.row_picture_count()
    };
    for start in (0..count).step_by(papo_sdk_ui::ALBUM_CELLS) {
        let layout = if reader {
            AlbumLayout::for_count((total - start).min(papo_sdk_ui::ALBUM_CELLS))
        } else {
            card.row_album()
        };
        let mut cells = Vec::new();
        let shown = layout.map_or(1, AlbumLayout::shown);
        for (index, photo) in card.pictures.iter().enumerate().skip(start).take(shown) {
            let MediaSource::EmbedPicture { embed, picture } = photo.source else {
                continue;
            };
            let place = MediaAt {
                index: position(at.index, index),
                ..at
            };
            let mut label = strings::embed_picture(index + 1, total);
            if let Some(alt) = &photo.alt_text {
                label = format!("{alt}. {label}");
            }
            let image = Shown {
                key: Some(MediaKey::gallery(at.account, embed, picture)),
                gif: photo.kind == AttachmentKind::Gif,
                hidden: false,
                label,
            };
            let base = if layout.is_none() {
                single_box(media_box(photo.size, bounds), look)
            } else {
                el()
            };
            let more = if index + 1 == count { total - count } else { 0 };
            let mut cell =
                picture_cell::<S>(base, place, &image, MediaFit::Fill, more, style, look);
            if reader {
                cell = cell.key(format!("reader-photo-{picture}"));
            }
            cells.push(cell);
        }
        if let Some(layout) = layout
            && cells.len() == shown
        {
            body = body.child(album(
                layout,
                layout.album_box(bounds),
                cells,
                if reader { shown } else { total },
                look,
            ));
        } else {
            body = body.children(cells);
        }
    }
    body
}

pub(crate) fn avatar_side(card: &LinkCard) -> f32 {
    if card.kind == papo_sdk_ui::CardKind::Repository {
        crate::design::PLAYER_COVER_PT
    } else {
        crate::design::CARD_MORE_PT
    }
}
