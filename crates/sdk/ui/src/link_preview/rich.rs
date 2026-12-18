//! Typed link metadata and row policy. Clients measure wrapping at the actual font and width.

use super::{
    AttachmentKind, CardPicture, LinkCard, MediaSize, PageLink, PlayerKind, ProviderPlayer, text,
};
use crate::{ALBUM_CELLS, AlbumLayout};
use papo_sdk::{Embed, EmbedQuote, MediaSource, Uuid};

/// Maximum number of relayed photos in the backend contract.
const MAX_PICTURES: usize = 8;

/// Layout inferred from the linked page and source metadata. Playback uses a separate provider allowlist.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
#[non_exhaustive]
pub enum CardKind {
    /// Custom embeds and unrecognized pages.
    #[default]
    Generic,
    /// Social post.
    Post,
    /// Community headline and excerpt.
    CommunityPost,
    /// Video page.
    Video,
    /// Music track.
    Track,
    /// Article excerpt.
    Article,
}

fn social_kind(page: &PageLink) -> Option<CardKind> {
    let host = page.host.strip_prefix("www.").unwrap_or(&page.host);
    match host {
        "x.com" | "twitter.com" | "mobile.twitter.com" | "fxtwitter.com" | "fixupx.com"
        | "vxtwitter.com" | "fixvx.com" | "girlcockx.com" => {
            let url = url::Url::parse(&page.address).ok()?;
            let mut parts = url.path_segments()?;
            parts.find(|key| key.eq_ignore_ascii_case("status"))?;
            let id = parts.next()?;
            (!id.is_empty() && id.bytes().all(|b| b.is_ascii_digit())).then_some(CardKind::Post)
        }
        "reddit.com" | "old.reddit.com" | "new.reddit.com" | "m.reddit.com" | "np.reddit.com"
        | "sh.reddit.com" | "redd.it" => {
            let url = url::Url::parse(&page.address).ok()?;
            let mut parts = url.path_segments()?;
            if host != "redd.it" {
                parts.find(|key| matches!(*key, "comments" | "gallery" | "s"))?;
            }
            (!parts.next()?.is_empty()).then_some(CardKind::CommunityPost)
        }
        _ => None,
    }
}

impl CardKind {
    pub(super) fn of(
        embed: &Embed,
        page: Option<&PageLink>,
        player: Option<&ProviderPlayer>,
    ) -> Self {
        if embed.source_type.as_deref() == Some("custom") {
            return Self::Generic;
        }
        if let Some(player) = player {
            return if player.kind() == PlayerKind::Audio {
                Self::Track
            } else {
                Self::Video
            };
        }
        if let Some(kind) = page.and_then(social_kind) {
            return kind;
        }
        match embed
            .details
            .as_ref()
            .and_then(|d| d.content_type.as_deref())
        {
            Some("article") => Self::Article,
            Some("video" | "video.movie" | "video.episode" | "video.other" | "video.tv_show") => {
                Self::Video
            }
            Some("music.song" | "music.album" | "music.playlist") => Self::Track,
            _ => Self::Generic,
        }
    }

    /// Maximum wrapped body lines at initial layout.
    #[must_use]
    pub fn body_lines(self) -> u32 {
        match self {
            Self::Post => 8,
            Self::Article | Self::CommunityPost => 3,
            _ => 2,
        }
    }
}

/// A single quoted post without recursive previews.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CardQuote {
    /// Display name.
    pub author_name: Option<String>,
    /// Provider handle.
    pub author_handle: Option<String>,
    /// Available text with paragraph breaks.
    pub text: Option<String>,
    /// Original timestamp.
    pub published_at: Option<String>,
    /// The server shortened the source text.
    pub truncated: bool,
}

fn handle(raw: Option<&str>) -> Option<String> {
    let name = raw?.trim().trim_start_matches('@');
    (!name.is_empty()).then(|| format!("@{name}"))
}

impl CardQuote {
    fn of(quote: &EmbedQuote) -> Option<Self> {
        let result = Self {
            author_name: text(quote.author_name.as_deref()),
            author_handle: handle(quote.author_handle.as_deref()),
            text: text(quote.text.as_deref()),
            published_at: text(quote.published_at.as_deref()),
            truncated: quote.truncated.unwrap_or_default(),
        };
        (result.text.is_some() || result.author_name.is_some() || result.author_handle.is_some())
            .then_some(result)
    }
}

/// Additional metadata. The original title and fields remain available to legacy layouts.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct CardDetails {
    /// Post author display name, separate from the legacy combined title.
    pub author_name: Option<String>,
    /// Provider handle.
    pub author_handle: Option<String>,
    /// Relayed author picture.
    pub avatar: Option<MediaSource>,
    /// Site icon from the authenticated picture relay, separate from the gallery.
    pub site_icon: Option<MediaSource>,
    /// Source publication timestamp.
    pub published_at: Option<String>,
    /// Server-side shortening independent of the row's line clamp.
    pub truncated: bool,
    /// Structured quote to display in place of the compatibility field.
    pub quote: Option<CardQuote>,
    /// The relayed media belong to the quoted post.
    pub media_from_quote: bool,
    /// Community name.
    pub community: Option<String>,
    /// Length of the track or video in seconds.
    pub duration_seconds: Option<u32>,
    /// Estimated reading time in minutes.
    pub reading_minutes: Option<u32>,
}

impl CardDetails {
    pub(super) fn of(id: Uuid, wire: &Embed, kind: CardKind) -> Self {
        let mut result = Self::default();
        if wire.source_type.as_deref() == Some("link")
            && let Some(icon) = &wire.site_icon
            && is_photo(&icon.mime_type)
            && let Ok(picture) = icon.id.parse::<Uuid>()
            && !picture.is_nil()
        {
            result.site_icon = Some(MediaSource::EmbedPicture { embed: id, picture });
        }
        if let Some(media) = wire
            .author
            .as_ref()
            .and_then(|author| author.media.as_ref())
            && media.mime_type.as_deref().is_some_and(is_photo)
        {
            result.avatar = Some(MediaSource::EmbedAvatar {
                embed: id,
                revision: revision(wire),
            });
        }
        if kind == CardKind::Post {
            result.author_name = text(
                wire.author
                    .as_ref()
                    .and_then(|author| author.name.as_deref()),
            );
        }
        if kind == CardKind::CommunityPost {
            result.community =
                text(wire.site_name.as_deref()).filter(|name| name.starts_with("r/"));
        }
        let Some(data) = &wire.details else {
            return result;
        };
        result.truncated = data.truncated.unwrap_or_default();
        if kind == CardKind::Generic {
            return result;
        }
        result.published_at = text(data.published_at.as_deref());
        result.duration_seconds = positive(data.duration_seconds).filter(|s| *s <= 86_400);
        match kind {
            CardKind::Post => {
                result.author_handle = handle(data.author_handle.as_deref());
                result.quote = data.quote.as_ref().and_then(CardQuote::of);
                result.media_from_quote = data.media_from_quote.unwrap_or_default();
            }
            CardKind::Article => {
                result.reading_minutes = positive(data.word_count)
                    .filter(|n| *n <= 1_000_000)
                    .map(|n| n.div_ceil(200));
            }
            _ => {}
        }
        result
    }
}

fn positive(value: Option<i64>) -> Option<u32> {
    u32::try_from(value?).ok().filter(|n| *n > 0)
}

pub(super) fn revision(wire: &Embed) -> String {
    wire.fetched_at
        .as_ref()
        .or(wire.created_at.as_ref())
        .cloned()
        .unwrap_or_default()
}

fn is_photo(mime: &str) -> bool {
    matches!(
        AttachmentKind::from_mime(mime, None),
        AttachmentKind::Image | AttachmentKind::Gif
    )
}

pub(super) fn gallery(embed: Uuid, wire: &Embed, kind: CardKind) -> Vec<CardPicture> {
    if !matches!(kind, CardKind::Post | CardKind::CommunityPost) {
        return Vec::new();
    }
    let mut seen = Vec::new();
    wire.pictures
        .iter()
        .flatten()
        .take(MAX_PICTURES)
        .filter_map(|item| {
            let picture = item.id.parse::<Uuid>().ok()?;
            if picture.is_nil() || seen.contains(&picture) || !is_photo(&item.mime_type) {
                return None;
            }
            seen.push(picture);
            let mime = item.mime_type.trim().to_ascii_lowercase();
            Some(CardPicture {
                source: MediaSource::EmbedPicture { embed, picture },
                size: match (positive(item.width), positive(item.height)) {
                    (Some(w), Some(h)) => MediaSize::exact(w, h),
                    _ => MediaSize::Unknown,
                },
                kind: AttachmentKind::from_mime(&mime, None),
                mime: Some(mime),
                alt_text: text(item.alt_text.as_deref()),
            })
        })
        .collect()
}

impl LinkCard {
    /// Maximum wrapped quote lines in a row.
    pub const QUOTE_LINES: u32 = 3;

    /// Gallery photos visible in the row. The viewer uses the whole list.
    #[must_use]
    pub fn row_picture_count(&self) -> usize {
        if self.video.is_some() {
            return 0;
        }
        self.pictures
            .len()
            .min(if self.kind == CardKind::CommunityPost {
                1
            } else {
                ALBUM_CELLS
            })
    }

    /// Album geometry for a post row, including its hidden count.
    #[must_use]
    pub fn row_album(&self) -> Option<AlbumLayout> {
        if self.kind != CardKind::Post || self.video.is_some() {
            return None;
        }
        AlbumLayout::for_count(self.pictures.len())
    }

    /// The body and the quoted text, without the legacy author title or duplicated fields.
    #[must_use]
    pub fn copy_text(&self) -> Option<String> {
        let quote = self.details.quote.as_ref().and_then(|q| q.text.as_deref());
        match (self.description.as_deref(), quote) {
            (Some(body), Some(quote)) => Some(format!("{body}\n\n{quote}")),
            (Some(body), None) | (None, Some(body)) => Some(body.to_owned()),
            (None, None) => self.title.clone(),
        }
    }

    /// Whether the card holds more than its row shows, so it offers Read more, Preview and
    /// (on Android) a tap on its text. Clients pass whether their layout cut the body at
    /// [`CardKind::body_lines`] and the quote at [`Self::QUOTE_LINES`], measured at the row's
    /// width, and whether any visible field label or value overflowed. Hidden gallery pictures and GitHub's generated image also open the reader.
    #[must_use]
    pub fn can_preview(
        &self,
        body_clipped: bool,
        quote_clipped: bool,
        fields_clipped: bool,
    ) -> bool {
        (self.video.is_none() && self.preview_image)
            || (body_clipped && self.description.is_some())
            || (fields_clipped && self.details.quote.is_none() && !self.fields.is_empty())
            || (quote_clipped
                && self
                    .details
                    .quote
                    .as_ref()
                    .is_some_and(|q| q.text.is_some()))
            // A card with a video draws neither its pictures nor a grid of them, here or in
            // the preview, so they are no reason to read more.
            || (self.video.is_none() && self.pictures.len() > self.row_picture_count())
    }
}

pub(super) fn picture(embed: Uuid, wire: &Embed) -> Option<CardPicture> {
    // A stored type distinguishes a materialized thumbnail from dimensions alone. The
    // backend relays that thumbnail first, falling back to the embed's stored image.
    let picture = wire
        .thumbnail
        .as_ref()
        .filter(|thumbnail| thumbnail.mime_type.is_some())
        .or(wire.image.as_ref())?;
    picture
        .mime_type
        .as_deref()
        .filter(|mime| mime.trim().to_ascii_lowercase().starts_with("image/"))?;
    let mime = picture
        .mime_type
        .as_deref()
        .map(str::trim)
        .map(str::to_ascii_lowercase)
        .filter(|mime| mime.starts_with("image/"));
    let kind = match AttachmentKind::from_mime(mime.as_deref().unwrap_or_default(), None) {
        AttachmentKind::Gif => AttachmentKind::Gif,
        _ => AttachmentKind::Image,
    };
    Some(CardPicture {
        alt_text: None,
        source: MediaSource::EmbedImage {
            embed,
            revision: revision(wire),
        },
        size: super::size(picture),
        kind,
        mime,
    })
}

#[cfg(test)]
mod tests;
