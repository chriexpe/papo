//! Translation of shared card facts. Classification, normalization and layout policy live in SDK UI.

use crate::media_source::FfiMediaSource;
use papo_sdk_ui as ui;

/// Card classification supplied by the shared projection.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCardKind {
    /// Older servers, custom embeds and unrecognized kinds.
    Generic,
    /// Social post.
    Post,
    /// Community headline and excerpt.
    CommunityPost,
    /// Code repository.
    Repository,
    /// Issue.
    Issue,
    /// Pull request.
    PullRequest,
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
            ui::CardKind::Repository => Self::Repository,
            ui::CardKind::Issue => Self::Issue,
            ui::CardKind::PullRequest => Self::PullRequest,
            ui::CardKind::Video => Self::Video,
            ui::CardKind::Track => Self::Track,
            ui::CardKind::Article => Self::Article,
            _ => Self::Generic,
        }
    }
}

/// Known issue or pull request badge.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCardState {
    /// Open for work.
    Open,
    /// Closed without merging.
    Closed,
    /// Merged pull request.
    Merged,
    /// Draft pull request.
    Draft,
}
impl FfiCardState {
    fn from_state(value: ui::CardState) -> Option<Self> {
        match value {
            ui::CardState::Open => Some(FfiCardState::Open),
            ui::CardState::Closed => Some(FfiCardState::Closed),
            ui::CardState::Merged => Some(FfiCardState::Merged),
            ui::CardState::Draft => Some(FfiCardState::Draft),
            _ => None,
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
    /// Repository in owner/name form.
    pub repository: Option<String>,
    /// Primary language.
    pub language: Option<String>,
    /// Star count, including an explicit zero.
    pub stars: Option<u64>,
    /// License identifier.
    pub license: Option<String>,
    /// Last repository or issue update.
    pub updated_at: Option<String>,
    /// Issue or pull request number.
    pub number: Option<u32>,
    /// Recognized badge state.
    pub state: Option<FfiCardState>,
    /// Comment count, including an explicit zero.
    pub comments: Option<u64>,
    /// Nonempty label names in server order.
    pub labels: Vec<String>,
}
impl From<ui::CardDetails> for FfiCardDetails {
    fn from(value: ui::CardDetails) -> Self {
        Self {
            author_name: value.author_name,
            author_handle: value.author_handle,
            avatar: value.avatar.map(Into::into),
            published_at: value.published_at,
            truncated: value.truncated,
            quote: value.quote.map(Into::into),
            media_from_quote: value.media_from_quote,
            community: value.community,
            duration_seconds: value.duration_seconds,
            reading_minutes: value.reading_minutes,
            repository: value.repository,
            language: value.language,
            stars: value.stars,
            license: value.license,
            updated_at: value.updated_at,
            number: value.number,
            state: value.state.and_then(FfiCardState::from_state),
            comments: value.comments,
            labels: value.labels,
        }
    }
}
