//! What the shown messages' link previews want loaded (`docs/design.md` §15.1, §15.2): their
//! relayed pictures at the boxes their cards draw, each kept with the exact SDK source it is
//! fetched from (its revision whole), and their relayed clips for the video store. Fetching
//! is `received_media`'s and `videos`'.

use std::sync::Arc;

use papo_sdk::{AccountId, MediaSource};
use papo_sdk_ui::{AttachmentKind, LinkPreview, MediaBounds};

use super::Shell;
use super::videos::{Wanting, device_px};
use crate::design::Look;
use crate::media_store::Want;
use crate::video_store::VideoWant;

impl Shell {
    /// What the link previews of `messages` (each with whether its clip may only show its
    /// first frame) want: their relayed pictures, kept with their exact sources in `relayed`,
    /// and their clips. For the showroom's account only the wants: the conversation's drawn
    /// players and relayed sources stay as its own pass left them.
    pub(super) fn previews_wanted(
        &mut self,
        account: AccountId,
        messages: &[(Arc<papo_sdk::Message>, bool)],
        look: &Look,
    ) -> (Vec<Want>, Vec<VideoWant>) {
        let shown = self.conversations.settings().link_previews;
        let boxes = PreviewBoxes {
            embed: self.embed_bounds(look),
            image: self.media_bounds(look),
            lead_gap_pt: crate::link_cards::rule_gap_pt(look, self.message_layout().density),
            scale: self.scale,
        };
        // Each message's previews, worked out once for its pictures and its clips.
        let mut previews: Vec<(Vec<LinkPreview>, bool)> = messages
            .iter()
            .map(|(message, still)| (crate::link_cards::previews(message, shown), *still))
            .collect();
        // Provider players start lazily on Play press (`shell/player_presses.rs`) or in Settings ›
        // Embedded players so merely scrolling near a link card does not load WPE WebKit (~25 MiB).
        // A timeline row gets its player key from the open conversation. A message
        // can omit channel_id. Recomputing wants (e.g. when a menu opens) must not
        // then discard the last layout of a player which is still on screen.
        let timeline = self
            .tabs
            .shown()
            .filter(|open| open.key.account == account)
            .map(|open| open.key.channel);
        let drawn: std::collections::HashSet<crate::provider_players::PlayerKey> = messages
            .iter()
            .zip(&previews)
            .flat_map(|((message, still), (previews, _))| {
                let channel = if *still {
                    message.channel_id.as_deref().and_then(|id| id.parse().ok())
                } else {
                    timeline
                };
                let id = message.id.as_deref().and_then(|id| id.parse().ok());
                previews.iter().filter_map(move |preview| {
                    let (LinkPreview::Card(card), Some(channel), Some(message)) =
                        (preview, channel, id)
                    else {
                        return None;
                    };
                    (card.track.is_some()
                        || matches!(card.video, Some(papo_sdk_ui::CardVideo::Provider(Some(_)))))
                    .then_some(crate::provider_players::PlayerKey {
                        account,
                        channel,
                        message,
                        embed: card.embed,
                    })
                })
            })
            .collect();
        // The panel can outlive the row's visible range. Keep only its own card
        // loaded, without starting a player or loading the message's other embeds.
        let reader = self
            .content
            .reader
            .as_ref()
            .filter(|r| r.at.account == account);
        if let Some(reader) = reader
            && !previews
                .iter()
                .any(|(list, _)| list.iter().any(|p| p.embed() == reader.embed))
            && let Some(card) = self.reader_card(reader)
        {
            previews.push((vec![card], true));
        }
        let mut pictures: Vec<(Want, MediaSource)> = previews
            .iter()
            .flat_map(|(previews, _)| pictures_of_previews(account, previews, &boxes))
            .collect();
        rich_pictures(
            &mut pictures,
            account,
            &previews,
            &boxes,
            reader.map(|r| r.embed),
        );
        // The shell's record of drawn players and relayed sources is the conversation's: a
        // sample's previews never play a provider and take their pictures from the bundle
        // (`crate::showroom`), so they leave both as they are.
        if !crate::showroom::is_sample(account) {
            self.players_drawn(&drawn);
            self.relayed = pictures
                .iter()
                .map(|(want, source)| (want.key, source.clone()))
                .collect();
        }
        let video_bounds = self.video_bounds(look);
        let clips = previews
            .iter()
            .flat_map(|(previews, still)| {
                clips_wanted(
                    previews,
                    boxes.embed,
                    boxes.lead_gap_pt,
                    &Wanting {
                        account,
                        own_sizes: &self.own_sizes,
                        revealed: &self.revealed,
                        bounds: video_bounds,
                        album_bounds: boxes.image,
                        scale: boxes.scale,
                        still: *still,
                    },
                )
            })
            .collect();
        (pictures.into_iter().map(|(want, _)| want).collect(), clips)
    }
}

/// What a preview's picture box is fitted to in the shown timeline.
struct PreviewBoxes {
    /// Embed size's bounds, for cards.
    embed: crate::link_cards::EmbedBounds,
    /// Image size's, for GIF links.
    image: MediaBounds,
    /// The density's lead gap, beside a card's rule.
    lead_gap_pt: f32,
    scale: f32,
}

/// The relayed pictures `previews` draw, each with the exact source it is fetched from.
fn pictures_of_previews(
    account: AccountId,
    previews: &[LinkPreview],
    boxes: &PreviewBoxes,
) -> Vec<(Want, MediaSource)> {
    previews
        .iter()
        .filter_map(|preview| {
            if matches!(preview,LinkPreview::Card(card) if card.row_picture_count()>0) {
                return None;
            }
            let picture = crate::link_cards::picture_box(
                preview,
                boxes.embed,
                boxes.image,
                boxes.lead_gap_pt,
            )?;
            let (key, source) = crate::link_cards::picture_key(account, preview)?;
            let gif = crate::link_cards::picture_of(preview)
                .is_some_and(|picture| picture.kind == AttachmentKind::Gif);
            let box_pt = picture.width_pt.max(picture.height_pt);
            Some((
                Want {
                    key,
                    // The relayed picture is the only one: no thumbnail before it.
                    thumbnail: false,
                    drawn: picture,
                    scale: boxes.scale,
                    hidden: false,
                    box_pt,
                    box_px: box_pt * boxes.scale,
                    gif,
                },
                source,
            ))
        })
        .collect()
}

/// What a card's author picture and album want: the cells its row shows, and every picture
/// of the card Quick Preview has open (`reader`).
fn rich_pictures(
    pictures: &mut Vec<(Want, MediaSource)>,
    account: AccountId,
    previews: &[(Vec<LinkPreview>, bool)],
    boxes: &PreviewBoxes,
    reader: Option<papo_sdk::Uuid>,
) {
    let mut badges = Vec::new();
    for (list, _) in previews {
        for preview in list {
            if let LinkPreview::Card(card) = preview {
                for source in [&card.details.avatar, &card.details.site_icon]
                    .into_iter()
                    .flatten()
                {
                    use crate::media_store::MediaKey;
                    let (key, box_pt) = match source {
                        MediaSource::EmbedAvatar { embed, revision } => (
                            MediaKey::embed_avatar(account, *embed, revision),
                            crate::link_cards::head::author_picture_side(),
                        ),
                        MediaSource::EmbedPicture { embed, picture } => (
                            MediaKey::gallery(account, *embed, *picture),
                            crate::design::READER_FAVICON_PT,
                        ),
                        _ => continue,
                    };
                    let drawn = papo_sdk_ui::MediaBox {
                        width_pt: box_pt,
                        height_pt: box_pt,
                        fit: papo_sdk_ui::MediaFit::Fill,
                    };
                    badges.push((
                        Want {
                            key,
                            thumbnail: false,
                            drawn,
                            scale: boxes.scale,
                            hidden: false,
                            box_pt,
                            box_px: box_pt * boxes.scale,
                            gif: false,
                        },
                        source.clone(),
                    ));
                }
                let reading = reader == Some(card.embed);
                let count = if reading && card.video.is_none() {
                    card.pictures.len()
                } else {
                    card.row_picture_count()
                };
                for photo in card.pictures.iter().take(count) {
                    let MediaSource::EmbedPicture { embed, picture } = photo.source else {
                        continue;
                    };
                    let key = crate::media_store::MediaKey::gallery(account, embed, picture);
                    let drawn = papo_sdk_ui::media_box(photo.size, boxes.embed.for_card(card));
                    let box_pt = drawn.width_pt.max(drawn.height_pt);
                    pictures.push((
                        Want {
                            key,
                            thumbnail: false,
                            drawn,
                            scale: boxes.scale,
                            hidden: false,
                            box_pt,
                            box_px: box_pt * boxes.scale,
                            gif: photo.kind == AttachmentKind::Gif,
                        },
                        photo.source.clone(),
                    ));
                }
            }
        }
    }
    pictures.extend(badges);
}

/// What the relayed clips of `previews` want, each alone in its card.
fn clips_wanted(
    previews: &[LinkPreview],
    embed_bounds: crate::link_cards::EmbedBounds,
    lead_gap_pt: f32,
    wanting: &Wanting<'_>,
) -> Vec<VideoWant> {
    previews
        .iter()
        .filter_map(|preview| {
            let (key, _) = crate::link_cards::clip_of(wanting.account, preview)?;
            let boxed = crate::link_cards::clip_box(preview, embed_bounds, lead_gap_pt)?;
            Some(VideoWant {
                key,
                box_px: device_px(boxed, wanting.scale),
                in_album: wanting.still,
                hidden: false,
            })
        })
        .collect()
}
