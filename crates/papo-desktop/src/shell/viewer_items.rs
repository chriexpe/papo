//! What the viewer steps through for a message (`docs/design.md` §14.8, §15.1): its pictures
//! and videos in their order, then its link previews' pictures and relayed clips, each with
//! where its whole picture comes from and its size before that decodes. Opening and stepping
//! are `viewer`'s.

use papo_sdk::{MediaSource, Message};
use papo_sdk_ui::{AttachmentKind, MediaSize};

use super::Shell;
use crate::media_store::MediaKey;
use crate::message_media::received::{
    MediaAt, MediaSurface, attachment_id, media_element_key, split,
};
use crate::viewer::ViewerItem;

/// Only a video awaiting its probe or an item without a preview needs to fill the room.
const SHAPE_LONG_PX: f32 = 8192.0;

/// The server never upscales thumbnails. Their dimensions give a lower bound for a
/// picture, so an estimate can grow when the original arrives without overshooting it.
#[expect(clippy::cast_precision_loss, reason = "picture and video sides")]
fn preview_px(size: MediaSize, video: bool) -> Option<[f32; 2]> {
    match size {
        MediaSize::Shape {
            width_px,
            height_px,
        } if video => {
            let scale = SHAPE_LONG_PX / width_px.max(height_px) as f32;
            Some([width_px as f32 * scale, height_px as f32 * scale])
        }
        MediaSize::Exact {
            width_px,
            height_px,
        }
        | MediaSize::Shape {
            width_px,
            height_px,
        } => Some([width_px as f32, height_px as f32]),
        MediaSize::Unknown => None,
    }
}

impl Shell {
    /// A video's probe can supply its dimensions while playing. Picture dimensions
    /// stay fixed between the initial placement and the full decode.
    pub(super) fn viewer_natural(&self) -> [f32; 2] {
        let Some(item) = self.viewer.as_ref().and_then(|viewer| viewer.item()) else {
            return [1.0, 1.0];
        };
        if item.video
            && let Some(video) = self.videos.view().get(item.key)
            && let crate::video_store::Reading::Read(info) = video.reading
            && let Some([width, height]) = info.video_px
        {
            #[expect(clippy::cast_precision_loss, reason = "video sides")]
            return [width as f32, height as f32];
        }
        item.natural_px
            .unwrap_or([SHAPE_LONG_PX, SHAPE_LONG_PX * 9.0 / 16.0])
    }

    /// Where the keyboard goes back to when the viewer closes: the picture it shows then. A
    /// card's photo past its row's album has no cell of its own there, so the album's last
    /// cell takes it; in Quick Preview, which draws every photo, the photo's own cell does.
    pub(super) fn viewer_return_focus(&self, viewer: &crate::viewer::Viewer) -> String {
        let Some(item) = viewer.item() else {
            return viewer.return_focus();
        };
        if !matches!(item.source, MediaSource::EmbedPicture { .. }) {
            return viewer.return_focus();
        }
        let mut at = MediaAt {
            index: item.index,
            ..viewer.at
        };
        if at.surface == MediaSurface::Reader {
            if self.content.reader.is_some() {
                return media_element_key(at);
            }
            // The preview closed while the viewer was open: the row's cell takes the keyboard.
            at.surface = MediaSurface::Timeline;
        }
        let Some(message) = self.message_at(at) else {
            return viewer.return_focus();
        };
        let first = crate::link_cards::attachment_count(&message);
        let Some(relative) = item.index.checked_sub(first) else {
            return viewer.return_focus();
        };
        let card_at = MediaAt {
            index: first + relative % papo_sdk_ui::MAX_PREVIEWS,
            ..at
        };
        let Some(papo_sdk_ui::LinkPreview::Card(card)) = self.preview_at(card_at) else {
            return viewer.return_focus();
        };
        let Some(last) = card.row_picture_count().checked_sub(1) else {
            return crate::timeline::rows::message_part_key(at.message);
        };
        let last = crate::link_cards::gallery_position(card_at.index, last);
        media_element_key(MediaAt {
            index: item.index.min(last),
            ..at
        })
    }

    /// What the viewer steps through for `message` of `account`, in the order they are drawn:
    /// its link previews' pictures and clips, then its pictures and videos, each at its place.
    pub(super) fn viewer_items(
        &self,
        account: papo_sdk::AccountId,
        message: &Message,
    ) -> Vec<ViewerItem> {
        let attachments = message.attachments.as_deref().unwrap_or_default();
        let (pictures, _) = split(attachments);
        let attached: Vec<ViewerItem> = pictures
            .iter()
            .filter_map(|index| {
                let attachment = &attachments[*index];
                let id = attachment_id(attachment)?;
                let kind = AttachmentKind::of(attachment);
                let key = MediaKey::attachment(account, id);
                let reported = MediaSize::of(attachment);
                let size = match self.own_sizes.get(&key).copied() {
                    Some(own @ MediaSize::Exact { .. }) => own,
                    Some(own) if reported == MediaSize::Unknown => own,
                    _ => reported,
                };
                Some(ViewerItem {
                    index: *index,
                    key,
                    name: attachment.original_file_name.clone().unwrap_or_default(),
                    gif: kind == AttachmentKind::Gif,
                    video: kind == AttachmentKind::Video,
                    source: MediaSource::Attachment(id),
                    natural_px: preview_px(size, kind == AttachmentKind::Video),
                })
            })
            .collect();
        let mut items = Vec::new();
        let shown = self.conversations.settings().link_previews;
        let first = crate::link_cards::attachment_count(message);
        for (place, preview) in crate::link_cards::previews(message, shown)
            .iter()
            .enumerate()
        {
            let index = first + place;
            let name = crate::link_cards::name_of(preview);
            if let papo_sdk_ui::LinkPreview::Card(card) = preview {
                for (number, photo) in card.pictures.iter().enumerate() {
                    let MediaSource::EmbedPicture { embed, picture } = photo.source else {
                        continue;
                    };
                    items.push(ViewerItem {
                        index: crate::link_cards::gallery_position(index, number),
                        key: MediaKey::gallery(account, embed, picture),
                        name: name.clone(),
                        gif: photo.kind == AttachmentKind::Gif,
                        video: false,
                        source: photo.source.clone(),
                        natural_px: preview_px(photo.size, false),
                    });
                }
                if !card.pictures.is_empty() && card.video.is_none() {
                    continue;
                }
            }
            if let Some((key, papo_sdk_ui::CardVideo::Clip { source, size, .. })) =
                crate::link_cards::clip_of(account, preview)
            {
                items.push(ViewerItem {
                    index,
                    key,
                    name,
                    gif: false,
                    video: true,
                    source: source.clone(),
                    natural_px: preview_px(*size, true),
                });
            } else if let (Some((key, source)), Some(picture)) = (
                crate::link_cards::picture_key(account, preview),
                crate::link_cards::picture_of(preview),
            ) {
                items.push(ViewerItem {
                    index,
                    key,
                    name,
                    gif: picture.kind == AttachmentKind::Gif,
                    video: false,
                    source,
                    natural_px: preview_px(picture.size, false),
                });
            }
        }
        items.extend(attached);
        items
    }
}
