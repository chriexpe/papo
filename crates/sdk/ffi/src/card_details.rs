//! Translation of shared card facts. Classification, normalization and layout policy live in SDK UI.

use crate::media_source::FfiMediaSource;
use papo_sdk_ui as ui;

/// Card classification supplied by the shared projection.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCardKind {
    /// Custom embeds and unrecognized pages.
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
impl From<ui::CardKind> for FfiCardKind {
    fn from(value: ui::CardKind) -> Self {
        match value {
            ui::CardKind::Post => Self::Post,
            ui::CardKind::CommunityPost => Self::CommunityPost,
            ui::CardKind::Video => Self::Video,
            ui::CardKind::Track => Self::Track,
            ui::CardKind::Article => Self::Article,
            _ => Self::Generic,
        }
    }
}

/// The full single-level quote.
#[derive(Clone, uniffi::Record)]
pub struct FfiCardQuote {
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
impl From<ui::CardQuote> for FfiCardQuote {
    fn from(value: ui::CardQuote) -> Self {
        Self {
            author_name: value.author_name,
            author_handle: value.author_handle,
            text: value.text,
            published_at: value.published_at,
            truncated: value.truncated,
        }
    }
}

/// Additional presentation metadata.
#[derive(Clone, uniffi::Record)]
pub struct FfiCardDetails {
    /// Post author display name, separate from the legacy combined title.
    pub author_name: Option<String>,
    /// Provider handle.
    pub author_handle: Option<String>,
    /// Relayed author picture.
    pub avatar: Option<FfiMediaSource>,
    /// Authenticated provider icon.
    pub site_icon: Option<FfiMediaSource>,
    /// Source publication timestamp.
    pub published_at: Option<String>,
    /// Server-side shortening independent of the row's line clamp.
    pub truncated: bool,
    /// Structured quote to display in place of the compatibility field.
    pub quote: Option<FfiCardQuote>,
    /// The relayed media belong to the quoted post.
    pub media_from_quote: bool,
    /// Community name.
    pub community: Option<String>,
    /// Length of the track or video in seconds.
    pub duration_seconds: Option<u32>,
    /// Estimated reading time in minutes.
    pub reading_minutes: Option<u32>,
}
impl From<ui::CardDetails> for FfiCardDetails {
    fn from(value: ui::CardDetails) -> Self {
        Self {
            author_name: value.author_name,
            author_handle: value.author_handle,
            avatar: value.avatar.map(Into::into),
            site_icon: value.site_icon.map(Into::into),
            published_at: value.published_at,
            truncated: value.truncated,
            quote: value.quote.map(Into::into),
            media_from_quote: value.media_from_quote,
            community: value.community,
            duration_seconds: value.duration_seconds,
            reading_minutes: value.reading_minutes,
        }
    }
}
