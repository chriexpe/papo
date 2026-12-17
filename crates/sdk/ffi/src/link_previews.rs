//! Shared preview anatomy and allowlisted player capabilities. Native widgets own explicit play consent.

use std::sync::Arc;

use papo_sdk_ui as ui;

use crate::{
    card_details::{FfiCardDetails, FfiCardKind},
    error::FfiError,
    media_source::FfiMediaSource,
    message::FfiMessage,
    people_records::FfiRgb,
    presentation_media::{FfiAttachmentKind, FfiMediaBounds, FfiMediaBox, FfiMediaSize},
    text_range::FfiTextRange,
};

/// Provider identities accepted by the shared player allowlist.
#[derive(Clone, uniffi::Enum)]
pub enum FfiPlayerProvider {
    /// `YouTube` video player.
    YouTube,
    /// `TikTok` video player.
    TikTok,
    /// Spotify audio player.
    Spotify,
    /// `SoundCloud` audio player.
    SoundCloud,
}
impl From<ui::PlayerProvider> for FfiPlayerProvider {
    fn from(value: ui::PlayerProvider) -> Self {
        match value {
            ui::PlayerProvider::YouTube => Self::YouTube,
            ui::PlayerProvider::TikTok => Self::TikTok,
            ui::PlayerProvider::Spotify => Self::Spotify,
            ui::PlayerProvider::SoundCloud => Self::SoundCloud,
        }
    }
}

/// Native placeholder and consent category for a provider's own player.
#[derive(Clone, uniffi::Enum)]
pub enum FfiPlayerKind {
    /// A video player.
    Video,
    /// An audio player.
    Audio,
}

/// Display facts before a provider page is allowed to load.
#[derive(Clone, uniffi::Record)]
pub struct FfiProviderPlayerView {
    /// Shared allowlisted provider.
    pub provider: FfiPlayerProvider,
    /// Video or audio placeholder.
    pub kind: FfiPlayerKind,
    /// Provider display name.
    pub name: String,
    /// Provider host shown beside an explicit open/play decision.
    pub host: String,
    /// Stable key for native per-provider consent settings.
    pub key: String,
    /// Reserved player width divided by height.
    pub aspect: f32,
}

/// Original validated provider identity; foreign code cannot fabricate a permitted navigation.
#[derive(uniffi::Object)]
pub struct FfiProviderPlayer {
    inner: ui::ProviderPlayer,
}
impl From<ui::ProviderPlayer> for FfiProviderPlayer {
    fn from(inner: ui::ProviderPlayer) -> Self {
        Self { inner }
    }
}
#[uniffi::export]
impl FfiProviderPlayer {
    /// Returns provider metadata without loading or exposing the player address.
    #[must_use]
    pub fn snapshot(&self) -> FfiProviderPlayerView {
        FfiProviderPlayerView {
            provider: self.inner.provider.into(),
            kind: match self.inner.kind() {
                ui::PlayerKind::Video => FfiPlayerKind::Video,
                ui::PlayerKind::Audio => FfiPlayerKind::Audio,
            },
            name: self.inner.provider.name().to_owned(),
            host: self.inner.provider.host().to_owned(),
            key: self.inner.provider.key().to_owned(),
            aspect: self.inner.aspect,
        }
    }
    /// Native playback calls this only after the user's play or allowed-site choice.
    #[must_use]
    pub fn address(&self) -> String {
        self.inner.address()
    }
    /// Validates a navigation against this original player, without broadening its provider policy.
    #[must_use]
    pub fn keeps(&self, address: &str) -> bool {
        self.inner.keeps(address)
    }
}

/// A safe page link already present in the original message's embed.
#[derive(Clone, uniffi::Record)]
pub struct FfiPageLink {
    /// HTTP or HTTPS page address; this is not an image source.
    pub address: String,
    /// Nonempty host for native confirmation and menu labels.
    pub host: String,
}
impl From<ui::PageLink> for FfiPageLink {
    fn from(value: ui::PageLink) -> Self {
        Self {
            address: value.address,
            host: value.host,
        }
    }
}

/// One nonempty authored card field, subject to the shared six-field limit.
#[derive(Clone, uniffi::Record)]
pub struct FfiCardField {
    /// Field label.
    pub label: String,
    /// Plain display value.
    pub value: String,
}

/// Picture metadata; its bytes always come from the account's server relay.
#[derive(Clone, uniffi::Record)]
pub struct FfiCardPicture {
    /// Account-mediated server image source.
    pub source: FfiMediaSource,
    /// Shared exact, shape-only or unknown size evidence.
    pub size: FfiMediaSize,
    /// Still picture or animated GIF classification.
    pub kind: FfiAttachmentKind,
    /// Server-stored media type when supplied.
    pub mime: Option<String>,
}
impl From<ui::CardPicture> for FfiCardPicture {
    fn from(value: ui::CardPicture) -> Self {
        Self {
            source: value.source.into(),
            size: value.size.into(),
            kind: value.kind.into(),
            mime: value.mime,
        }
    }
}

/// One photo with its text alternative, separate from the standalone GIF record.
#[derive(Clone, uniffi::Record)]
pub struct FfiGalleryPicture {
    /// Image data and the authenticated source.
    pub picture: FfiCardPicture,
    /// Provider-supplied text alternative.
    pub alt_text: Option<String>,
}

impl From<ui::CardPicture> for FfiGalleryPicture {
    fn from(mut value: ui::CardPicture) -> Self {
        Self {
            alt_text: value.alt_text.take(),
            picture: value.into(),
        }
    }
}

/// A provider player or a server-relayed clip, preserving their different load policies.
#[derive(Clone, uniffi::Enum)]
pub enum FfiCardVideo {
    /// None means the provider cannot be embedded; the poster may still open the page.
    Provider {
        /// Original allowlisted player, absent when only the provider page may be opened.
        player: Option<Arc<FfiProviderPlayer>>,
    },
    /// A clip fetched through the owning account's shared media store.
    Clip {
        /// Account-mediated relay identity for the clip bytes.
        source: FfiMediaSource,
        /// Shared exact, shape-only or unknown dimension evidence.
        size: FfiMediaSize,
        /// Server-stored media type used by shared clip classification.
        mime: String,
    },
}
impl From<ui::CardVideo> for FfiCardVideo {
    fn from(value: ui::CardVideo) -> Self {
        match value {
            ui::CardVideo::Provider(player) => Self::Provider {
                player: player.map(|inner| Arc::new(inner.into())),
            },
            ui::CardVideo::Clip { source, size, mime } => Self::Clip {
                source: source.into(),
                size: size.into(),
                mime,
            },
        }
    }
}

/// One shared card anatomy; absent parts remain absent.
#[derive(Clone, uniffi::Record)]
pub struct FfiLinkCardView {
    /// Shared classification, including the generic fallback.
    pub kind: FfiCardKind,
    /// Full optional metadata for this card.
    pub details: FfiCardDetails,
    /// Available gallery photos in viewer order.
    pub pictures: Vec<FfiGalleryPicture>,
    /// Gallery cells visible in a timeline row.
    pub row_picture_count: u64,
    /// Maximum wrapped body lines in the row.
    pub body_lines: u32,
    /// Maximum wrapped quote lines in the row.
    pub quote_lines: u32,
    /// Backend embed identity.
    pub embed_id: String,
    /// Page opened by the title or explicit native link action.
    pub page: Option<FfiPageLink>,
    /// Original sRGB rule colour; the native theme applies its contrast floor.
    pub colour: Option<FfiRgb>,
    /// Provider or site display name.
    pub provider: Option<String>,
    /// Author display name.
    pub author: Option<String>,
    /// Title displayed by the shared anatomy.
    pub title: Option<String>,
    /// Description displayed by the shared anatomy.
    pub description: Option<String>,
    /// Shared bounded field list in server order.
    pub fields: Vec<FfiCardField>,
    /// Server-relayed picture or poster.
    pub picture: Option<FfiCardPicture>,
    /// Provider player or server-relayed clip.
    pub video: Option<FfiCardVideo>,
    /// Validated provider track player.
    pub track: Option<Arc<FfiProviderPlayer>>,
    /// Plain footer text.
    pub footer: Option<String>,
}

/// Immutable original card, retained so later layout uses exactly the same shared anatomy.
#[derive(uniffi::Object)]
pub struct FfiLinkCard {
    inner: ui::LinkCard,
}
impl FfiLinkCard {
    pub(crate) fn new(inner: ui::LinkCard) -> Self {
        Self { inner }
    }
}

#[uniffi::export]
impl FfiLinkCard {
    /// Transfers all card parts together; images and provider pages are never loaded here.
    pub fn snapshot(&self) -> FfiLinkCardView {
        let value = &self.inner;
        FfiLinkCardView {
            kind: value.kind.into(),
            details: value.details.clone().into(),
            pictures: value.pictures.iter().cloned().map(Into::into).collect(),
            row_picture_count: value.row_picture_count() as u64,
            body_lines: value.kind.body_lines(),
            quote_lines: ui::LinkCard::QUOTE_LINES,
            embed_id: value.embed.to_string(),
            page: value.page.clone().map(Into::into),
            colour: value.colour.map(Into::into),
            provider: value.provider.clone(),
            author: value.author.clone(),
            title: value.title.clone(),
            description: value.description.clone(),
            fields: value
                .fields
                .iter()
                .map(|value| FfiCardField {
                    label: value.label.clone(),
                    value: value.value.clone(),
                })
                .collect(),
            picture: value.picture.clone().map(Into::into),
            video: value.video.clone().map(Into::into),
            track: value.track.clone().map(|inner| Arc::new(inner.into())),
            footer: value.footer.clone(),
        }
    }

    /// Text for the reader clipboard action, including one level of quotation.
    #[must_use]
    pub fn copy_text(&self) -> Option<String> {
        self.inner.copy_text()
    }

    /// Whether the card offers Read more, Preview and a tap on its text: pass whether the row's
    /// layout cut the body at `body_lines` and the quote at `quote_lines`. A card with nothing
    /// more to show offers none of them.
    #[must_use]
    pub fn can_preview(&self, body_clipped: bool, quote_clipped: bool) -> bool {
        self.inner.can_preview(body_clipped, quote_clipped)
    }

    /// Applies the SDK's picture, clip and provider-poster geometry inside native measured bounds.
    ///
    /// # Errors
    /// Returns `FfiError::InvalidInput` if either supplied layout bound is nonfinite
    /// or nonpositive.
    pub fn media_box(&self, bounds: FfiMediaBounds) -> Result<Option<FfiMediaBox>, FfiError> {
        Ok(ui::card_box(&self.inner, bounds.try_into()?).map(Into::into))
    }
}

/// Shared ordered preview choice; a bare GIF/picture is media rather than a card.
#[derive(Clone, uniffi::Enum)]
pub enum FfiLinkPreview {
    /// Full original card anatomy and layout capability.
    Card {
        /// Original shared card and its layout capability.
        card: Arc<FfiLinkCard>,
    },
    /// Bare media using Image size and the account-mediated relay source.
    Media {
        /// Exact backend embed UUID.
        embed_id: String,
        /// Safe original page link, when present.
        page: Option<FfiPageLink>,
        /// Shared optional media title.
        title: Option<String>,
        /// Account-mediated picture metadata and dimensions.
        picture: FfiCardPicture,
    },
}
impl From<ui::LinkPreview> for FfiLinkPreview {
    fn from(value: ui::LinkPreview) -> Self {
        match value {
            ui::LinkPreview::Card(value) => Self::Card {
                card: Arc::new(FfiLinkCard { inner: *value }),
            },
            ui::LinkPreview::Media(value) => Self::Media {
                embed_id: value.embed.to_string(),
                page: value.page.map(Into::into),
                title: value.title,
                picture: value.picture.into(),
            },
        }
    }
}
#[uniffi::export]
impl FfiMessage {
    /// Produces the shared capped preview list in original link order, without fetching any source.
    pub fn link_previews(&self) -> Vec<FfiLinkPreview> {
        ui::link_previews(&self.inner)
            .into_iter()
            .map(Into::into)
            .collect()
    }
}

/// A web address in a card's plain text and the link it opens.
#[derive(Clone, uniffi::Record)]
pub struct FfiWebAddress {
    /// Where it is in the text, in UTF-16 code units.
    pub range: FfiTextRange,
    /// The `http` or `https` link it opens.
    pub url: String,
}

/// The web addresses in a card's or a quoted post's plain text, by the same rules as a
/// message's bare addresses, so Quick Preview's links match the message's on every client.
#[uniffi::export]
#[must_use]
pub fn card_web_addresses(text: &str) -> Vec<FfiWebAddress> {
    ui::message_content::web_addresses(text)
        .into_iter()
        .map(|(bytes, url)| FfiWebAddress {
            range: FfiTextRange::from_bytes(text, &bytes),
            url,
        })
        .collect()
}

#[cfg(test)]
mod tests;
