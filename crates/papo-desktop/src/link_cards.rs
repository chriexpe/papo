//! A message's link previews (`docs/design.md` §15.1–§15.3, D8a): which it draws (the SDK's
//! anatomy, none with Show link previews off), where each one's picture or clip sits among the
//! message's media, and what a press on a card asks for. Drawing is `view`'s.
//!
//! A message's media are addressed by one place (`MediaAt::index`): its attachments first, then
//! the pictures of its previews, so the viewer, the media menu, Retry and saving reach a card's
//! picture as they reach an attachment. Every picture and clip is the server's relay; the only
//! address a card opens is the page's, through §9's link rules.

use papo_sdk::{AccountId, MediaSource, Message, Uuid};
use papo_sdk_ui::{
    CardPicture, CardVideo, EmbedSizeSetting, LinkCard, LinkPreview, MediaBounds, MediaBox,
    ProviderPlayer, media_box,
};

use crate::media_store::MediaKey;
use crate::message_media::received::MediaAt;
use crate::provider_players::PlayerKey;

mod address;
mod dates;
pub(crate) mod drawing;
pub(crate) mod gallery;
pub(crate) mod head;
pub(crate) mod more;
pub(crate) mod player;
mod portrait;
mod posts;
pub(crate) mod prose;
pub(crate) mod provider_marks;
pub(crate) mod quote;
pub(crate) mod reading;
mod refused;
mod track;
pub(crate) mod view;

/// What a press on a card asks for, besides its picture's (which are media presses) and its
/// title's (a link press).
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum CardPress {
    /// Read more: Quick Preview opens beside the card (`papo-link-cards-design.md` §3).
    Preview,
    /// The card's menu, beside the pointer at `at` (window points).
    Menu([f32; 2]),
    /// A provider video's play disc where it never plays (pins, search, a confirmation): the
    /// page opens in the browser, by §9's link rules.
    OpenInBrowser,
}

/// The previews `message` draws: none with Show link previews off (`shown`), so nothing is drawn
/// or reserved.
pub(crate) fn previews(message: &Message, shown: bool) -> Vec<LinkPreview> {
    if !shown {
        return Vec::new();
    }
    papo_sdk_ui::link_previews(message)
}

/// The number of `message`'s attachments: its previews' places follow them.
pub(crate) fn attachment_count(message: &Message) -> usize {
    message.attachments.as_deref().map_or(0, <[_]>::len)
}

/// One piece of a message's media, by its place.
#[derive(Clone)]
pub(crate) enum MediaItem {
    /// An attachment (the place is one of its attachments').
    Attachment,
    /// A link preview.
    Preview(Box<LinkPreview>),
}

/// The media item at place `index` of `message`: an attachment, else the preview after them.
pub(crate) fn media_item(message: &Message, index: usize, shown: bool) -> Option<MediaItem> {
    let attachments = message.attachments.as_deref().unwrap_or_default();
    if index < attachments.len() {
        return Some(MediaItem::Attachment);
    }
    let relative = index - attachments.len();
    let mut preview = previews(message, shown)
        .into_iter()
        .nth(relative % papo_sdk_ui::MAX_PREVIEWS)?;
    // Reserve the first three slots for original cards, then one group per gallery position.
    if let Some(photo) = (relative / papo_sdk_ui::MAX_PREVIEWS).checked_sub(1) {
        let LinkPreview::Card(card) = &mut preview else {
            return None;
        };
        card.picture = Some(card.pictures.get(photo)?.clone());
        card.video = None;
        card.track = None;
    }
    Some(MediaItem::Preview(Box::new(preview)))
}

/// The media place of photo `photo` of the card at place `card` (`MediaAt::index`): after the
/// places of the message's attachments and of its (at most three) cards, one group of three
/// places per photo, so each photo of each card has its own and none takes another card's.
pub(crate) fn gallery_position(card: usize, photo: usize) -> usize {
    card + (photo + 1) * papo_sdk_ui::MAX_PREVIEWS
}

/// A preview's picture: a card's (its poster for a video), or a GIF link's.
pub(crate) fn picture_of(preview: &LinkPreview) -> Option<&CardPicture> {
    match preview {
        LinkPreview::Card(card) => card.picture.as_ref(),
        LinkPreview::Media(media) => Some(&media.picture),
    }
}

/// Whether a card plays through a provider's page: its provider video (not a clip the server
/// relays) or its track.
pub(crate) fn plays_on_provider(preview: &LinkPreview) -> bool {
    matches!(preview, LinkPreview::Card(card) if card.track.is_some()) || is_provider_video(preview)
}

/// A card's provider video, when it is the provider's player (not a clip the server relays).
pub(crate) fn is_provider_video(preview: &LinkPreview) -> bool {
    matches!(preview, LinkPreview::Card(card) if matches!(card.video, Some(CardVideo::Provider(_))))
}

/// A card's provider player, when its video or track is an allowlisted provider's (the SDK's
/// descriptor): the player's key at `at` and the descriptor.
pub(crate) fn player_of(
    at: MediaAt,
    preview: &LinkPreview,
) -> Option<(PlayerKey, &ProviderPlayer)> {
    let LinkPreview::Card(card) = preview else {
        return None;
    };
    let ((Some(CardVideo::Provider(Some(player))), _) | (_, Some(player))) =
        (&card.video, &card.track)
    else {
        return None;
    };
    let key = PlayerKey {
        account: at.account,
        channel: at.channel,
        message: at.message,
        embed: card.embed,
    };
    Some((key, player))
}

/// A preview's relayed clip: its key and its source.
pub(crate) fn clip_of(account: AccountId, preview: &LinkPreview) -> Option<(MediaKey, &CardVideo)> {
    let LinkPreview::Card(card) = preview else {
        return None;
    };
    match &card.video {
        Some(video @ CardVideo::Clip { .. }) => {
            Some((MediaKey::embed_clip(account, card.embed), video))
        }
        _ => None,
    }
}

/// The store's key of a preview's picture, and the exact SDK source it is fetched from.
pub(crate) fn picture_key(
    account: AccountId,
    preview: &LinkPreview,
) -> Option<(MediaKey, MediaSource)> {
    if let MediaSource::EmbedPicture { embed, picture } = picture_of(preview)?.source {
        return Some((
            MediaKey::gallery(account, embed, picture),
            MediaSource::EmbedPicture { embed, picture },
        ));
    }
    let (embed, revision) = relayed_picture(preview)?;
    Some((
        MediaKey::embed_picture(account, embed, revision),
        MediaSource::EmbedImage {
            embed,
            revision: revision.to_owned(),
        },
    ))
}

/// The embed whose relayed picture a preview draws, and that picture's revision.
fn relayed_picture(preview: &LinkPreview) -> Option<(Uuid, &str)> {
    match &picture_of(preview)?.source {
        MediaSource::EmbedImage { embed, revision } => Some((*embed, revision.as_str())),
        _ => None,
    }
}

/// What a preview is spoken and saved as: its title, else its page's host, else nothing.
pub(crate) fn name_of(preview: &LinkPreview) -> String {
    let title = match preview {
        LinkPreview::Card(card) => card.title.as_deref(),
        LinkPreview::Media(media) => media.title.as_deref(),
    };
    title
        .or_else(|| preview.page().map(|page| page.host.as_str()))
        .unwrap_or_default()
        .to_owned()
}

/// The provider a card names: its provider or site, else its page's host.
pub(crate) fn provider_of(preview: &LinkPreview) -> String {
    let named = match preview {
        LinkPreview::Card(card) => card.provider.as_deref(),
        LinkPreview::Media(_) => None,
    };
    named
        .or_else(|| preview.page().map(|page| page.host.as_str()))
        .unwrap_or_default()
        .to_owned()
}

/// The embed a preview's picture belongs to, and its revision, for a save.
pub(crate) fn saved_source(preview: &LinkPreview) -> Option<(Uuid, String)> {
    relayed_picture(preview).map(|(embed, revision)| (embed, revision.to_owned()))
}

/// The gap between a card's rule and its parts (§15.1): its density's lead gap (10 pt at
/// Normal), whatever the row's lead is (none when Show avatars and Show times are both off).
pub(crate) fn rule_gap_pt(look: &crate::design::Look, density: crate::design::Density) -> f32 {
    look.spacing(density).lead_gap_pt
}

/// Limits for a card and its media, after applying the available screen space.
#[derive(Clone, Copy)]
pub(crate) struct EmbedBounds {
    pub(crate) regular: MediaBounds,
    pub(crate) portrait: MediaBounds,
}

impl EmbedBounds {
    /// Medium gives portraits the Large preset so that they can use the height
    /// beside their caption. Custom always honors the user's two sliders.
    pub(crate) fn new(setting: EmbedSizeSetting, width_pt: f32, height_pt: f32) -> Self {
        let fit = |size: EmbedSizeSetting| {
            MediaBounds::of_max_size(size.max_size_pt(), width_pt, height_pt)
        };
        let regular = fit(setting);
        let portrait = match setting {
            EmbedSizeSetting::Medium => fit(EmbedSizeSetting::Large),
            _ => regular,
        };
        Self { regular, portrait }
    }

    pub(crate) fn for_card(self, card: &LinkCard) -> MediaBounds {
        if card.portrait_size().is_some() {
            self.portrait
        } else {
            self.regular
        }
    }
}

/// A portrait player shares the row with both its controls and its caption.
fn player_controls_pt(card: &LinkCard) -> f32 {
    let player = matches!(card.video, Some(CardVideo::Provider(Some(_))));
    if (player && card.portrait_size().is_some())
        || (cfg!(windows) && (player || card.track.is_some()))
    {
        crate::design::PLAYER_GLASS_PT + crate::design::PLAYER_GLASS_GAP_PT
    } else {
        0.0
    }
}

/// The bounds of a card's picture: Embed size's, less the rule and the lead gap beside it, so
/// the card is as wide as Embed size.
pub(crate) fn picture_bounds(
    card: &LinkCard,
    embed_bounds: MediaBounds,
    lead_gap_pt: f32,
) -> MediaBounds {
    let controls_pt = player_controls_pt(card);
    MediaBounds {
        max_width_pt: (embed_bounds.max_width_pt
            - crate::design::CARD_RULE_PT
            - lead_gap_pt
            - controls_pt)
            .max(1.0),
        max_height_pt: embed_bounds.max_height_pt,
    }
}

/// The box a preview's picture (or poster) is drawn in: a card's within `embed_bounds` (with
/// the density's `lead_gap_pt`), a GIF link's within `image_bounds`; none without one, or for a
/// clip, which plays as a video.
pub(crate) fn picture_box(
    preview: &LinkPreview,
    embed_bounds: EmbedBounds,
    image_bounds: MediaBounds,
    lead_gap_pt: f32,
) -> Option<MediaBox> {
    match preview {
        LinkPreview::Card(card) => match card.video {
            Some(CardVideo::Clip { .. }) => None,
            _ => portrait::row_box(
                card,
                picture_bounds(card, embed_bounds.for_card(card), lead_gap_pt),
            ),
        },
        LinkPreview::Media(media) => Some(media_box(media.picture.size, image_bounds)),
    }
}

/// The box a preview's relayed clip plays in, within `embed_bounds` (with the density's
/// `lead_gap_pt`); none for a preview without one.
pub(crate) fn clip_box(
    preview: &LinkPreview,
    embed_bounds: EmbedBounds,
    lead_gap_pt: f32,
) -> Option<MediaBox> {
    let LinkPreview::Card(card) = preview else {
        return None;
    };
    match card.video {
        Some(CardVideo::Clip { .. }) => portrait::row_box(
            card,
            picture_bounds(card, embed_bounds.for_card(card), lead_gap_pt),
        ),
        _ => None,
    }
}

#[cfg(test)]
mod tests;
