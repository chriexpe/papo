//! What a message's link previews show (`docs/design.md` §15.1): which embeds become previews,
//! in what order and how many, a card's parts, a link to a bare GIF drawn as media, and whether
//! a video is the provider's player or a clip the server relays.
//! Page URLs and source metadata determine the layout. Whether a provider's
//! player may load, and from where, is [`crate::provider_player`]'s: the server's player page,
//! else the one the card's page names (a `TikTok` video, a Spotify or `SoundCloud`
//! track).
//! Owns only the rules, from the wire alone; drawing, the colour's contrast, the words and the
//! Show link previews setting are the client's.
//!
//! Every picture is the server's relay of what it downloaded ([`MediaSource::EmbedImage`]) and
//! every clip its video relay ([`MediaSource::EmbedVideo`]). The only addresses a preview exposes
//! are the page's own, which the message already links, and an allowlisted provider's player,
//! rebuilt from its parsed id and loaded only once you press play: the embed's media, author and
//! icon addresses are never handed out, so showing a preview cannot contact the site.

mod rich;
pub use rich::{CardDetails, CardKind, CardQuote};

use papo_sdk::{Embed, EmbedMedia, MediaSource, Message, Uuid};

use crate::attachment_kind::AttachmentKind;
use crate::hex_colour::hex_colour;
use crate::media_box::{MediaBounds, MediaBox, MediaFit, MediaSize, largest_of_shape, media_box};
use crate::provider_player::{PLAYER_ASPECT, PlayerKind, ProviderPlayer};

/// The most previews a message draws, in link order; a fourth link stays text.
pub const MAX_PREVIEWS: usize = 3;

/// The most fields a card draws, three to a row.
pub const MAX_FIELDS: usize = 6;

/// The shape a card picture without a width and height is reserved at (width over height).
pub const UNSIZED_PICTURE_ASPECT: f32 = 1.91;

/// The server's `fetch_method` for a link straight to a GIF (or a GIF provider's page): its
/// picture is the animated GIF itself.
const FETCH_METHOD_GIF: &str = "gif";

/// One link preview.
#[derive(Clone, Debug, PartialEq)]
pub enum LinkPreview {
    /// A card: the rule, provider line, title, description, fields, picture and footer.
    Card(Box<LinkCard>),
    /// A link to a bare picture or GIF: media at Image size, with no rule and no provider line.
    Media(PreviewMedia),
}

impl LinkPreview {
    /// The embed this preview shows.
    #[must_use]
    pub fn embed(&self) -> Uuid {
        match self {
            LinkPreview::Card(card) => card.embed,
            LinkPreview::Media(media) => media.embed,
        }
    }

    /// The page this preview links to, when it has a safe one.
    #[must_use]
    pub fn page(&self) -> Option<&PageLink> {
        match self {
            LinkPreview::Card(card) => card.page.as_ref(),
            LinkPreview::Media(media) => media.page.as_ref(),
        }
    }
}

/// A card's parts; a part the embed lacks is `None` or empty.
#[derive(Clone, Debug, PartialEq)]
pub struct LinkCard {
    /// Shared layout selected for this page.
    pub kind: CardKind,
    /// The page supplies a generated image worth opening even if all text fits.
    pub(crate) preview_image: bool,
    /// Additional preview facts and the full quote, when present.
    pub details: CardDetails,
    /// Ordered relayed photos. The first replaces the legacy thumbnail in a gallery.
    pub pictures: Vec<CardPicture>,
    /// The embed's UUID.
    pub embed: Uuid,
    /// The page the title opens.
    pub page: Option<PageLink>,
    /// The embed's own colour for the rule, as sRGB; the client moves it to its contrast floor.
    pub colour: Option<[u8; 3]>,
    /// The provider's or site's name.
    pub provider: Option<String>,
    /// The author's name.
    pub author: Option<String>,
    /// The title, which is the link.
    pub title: Option<String>,
    /// The description.
    pub description: Option<String>,
    /// Up to [`MAX_FIELDS`] fields, in the embed's order.
    pub fields: Vec<CardField>,
    /// The picture, or a video's poster.
    pub picture: Option<CardPicture>,
    /// A video, whose poster is `picture` when the server relayed one.
    pub video: Option<CardVideo>,
    /// A provider's audio player (Spotify, `SoundCloud`) that the page names, whose cover is
    /// `picture` (§15.4).
    pub track: Option<ProviderPlayer>,
    /// The footer's text.
    pub footer: Option<String>,
}

/// A preview's page: the address the message links, and its host for menus.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PageLink {
    /// An `http` or `https` address.
    pub address: String,
    /// Its host, never empty.
    pub host: String,
}

/// One field of a card.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CardField {
    /// The label, never empty.
    pub label: String,
    /// The value, never empty.
    pub value: String,
}

/// A picture the server relays.
#[derive(Clone, Debug, PartialEq)]
pub struct CardPicture {
    /// Text alternative provided for a gallery photo.
    pub alt_text: Option<String>,
    /// Server relay for a thumbnail or gallery picture.
    pub source: MediaSource,
    /// Its size as the embed gives it.
    pub size: MediaSize,
    /// Whether it is a still picture or a GIF.
    pub kind: AttachmentKind,
    /// Its media type as the server stored it (`image/webp`, `image/gif`…), when sent.
    pub mime: Option<String>,
}

/// The video a card shows.
#[derive(Clone, Debug, PartialEq)]
pub enum CardVideo {
    /// The provider's own player, which only a `WebView` can load: the poster stands for it
    /// until you press play. `None` when the player page isn't an allowlisted provider's, so
    /// it never loads and the poster only opens the page in the browser.
    Provider(Option<ProviderPlayer>),
    /// A clip the server relays, played like a video file.
    Clip {
        /// Always [`MediaSource::EmbedVideo`].
        source: MediaSource,
        /// Its size, else its poster's.
        size: MediaSize,
        /// Its media type, `video/…`.
        mime: String,
    },
}

/// A link to a bare picture or GIF, drawn as media.
#[derive(Clone, Debug, PartialEq)]
pub struct PreviewMedia {
    /// The embed's UUID.
    pub embed: Uuid,
    /// The page or picture address the message links.
    pub page: Option<PageLink>,
    /// The embed's title, for the spoken label.
    pub title: Option<String>,
    /// The picture.
    pub picture: CardPicture,
}

/// The previews `message` draws: its embeds in the server's order (the order of the links in
/// the text), each that has something to show, at most [`MAX_PREVIEWS`].
#[must_use]
pub fn link_previews(message: &Message) -> Vec<LinkPreview> {
    let embeds = message.embeds.as_deref().unwrap_or_default();
    let mut addresses = None;
    let mut previews: Vec<_> = embeds
        .iter()
        .filter_map(|embed| {
            let mut item = preview(embed)?;
            // Classify players from the canonical page, but show and open the link
            // the sender shared. Match it in the message to retain any fragment.
            if embed.source_type.as_deref() == Some("link")
                && let LinkPreview::Card(card) = &mut item
                && let Some(source) = embed.source_url.as_deref().and_then(page_link)
                && let Some(content) = message.content.as_deref()
                && let Some(original) = addresses
                    .get_or_insert_with(|| crate::message_content::web_addresses(content))
                    .iter()
                    .find_map(|(_, address)| shared_link(address, &source))
            {
                card.page = Some(original);
            }
            Some(item)
        })
        .take(MAX_PREVIEWS)
        .collect();
    // A proxy can supply the publisher's canonical page in place of the shared URL.
    // Older servers omit the original link. Never guess between multiple links or cards.
    if let [embed] = embeds
        && embed.source_url.is_none()
        && embed.source_type.as_deref() == Some("link")
        && let [LinkPreview::Card(card)] = previews.as_mut_slice()
        && let Some(page) = &mut card.page
        && let Some(source) = message.content.as_deref()
        && let Some(original) = shared_post(source, page)
    {
        *page = original;
    }
    previews
}

/// Whether `message` hides its text (`docs/design.md` §16, "A GIF-only message hides its
/// link"): the text is one link and nothing else, and the server made it a `gif` embed, so
/// only the GIF shows. A copy of the message still copies the link; that is the client's.
#[must_use]
pub fn hides_text(message: &Message) -> bool {
    let text = message.content.as_deref().unwrap_or_default().trim();
    let one_link = !text.is_empty()
        && !text.contains(char::is_whitespace)
        && url::Url::parse(text).is_ok_and(|url| matches!(url.scheme(), "http" | "https"));
    one_link && matches!(link_previews(message).as_slice(), [LinkPreview::Media(_)])
}

/// The preview `embed` makes, or `None` when the server found nothing to show.
#[must_use]
pub fn preview(embed: &Embed) -> Option<LinkPreview> {
    let id = embed.id.as_deref()?.parse::<Uuid>().ok()?;
    let page = embed.url.as_deref().and_then(page_link);
    let picture = rich::picture(id, embed);
    if embed.fetch_method.as_deref() == Some(FETCH_METHOD_GIF) {
        return Some(LinkPreview::Media(PreviewMedia {
            embed: id,
            page,
            title: text(embed.title.as_deref()),
            picture: picture?,
        }));
    }
    // A player the page names: an allowlisted provider's link (derived, never fetched).
    let named = page
        .as_ref()
        .and_then(|page| ProviderPlayer::from_page_address(&page.address));
    let kind = CardKind::of(embed, page.as_ref(), named.as_ref());
    let (named_video, track) = match named {
        Some(player) if player.kind() == PlayerKind::Audio => (None, Some(player)),
        named => (named, None),
    };
    let details = CardDetails::of(id, embed, kind);
    let provider = text(embed.provider.as_deref())
        .or_else(|| text(embed.site_name.as_deref()))
        .or_else(|| {
            details.site_icon.as_ref()?;
            Some(page.as_ref()?.host.clone())
        });
    let pictures = rich::gallery(id, embed, kind);
    let picture = picture.or_else(|| pictures.first().cloned());
    let card = LinkCard {
        kind,
        preview_image: embed.source_type.as_deref() != Some("custom")
            && picture.is_some()
            && page
                .as_ref()
                .is_some_and(|p| matches!(p.host.as_str(), "github.com" | "www.github.com")),
        details,
        pictures,
        embed: id,
        page,
        colour: embed.color.as_deref().and_then(hex_colour),
        provider,
        author: text(
            embed
                .author
                .as_ref()
                .and_then(|author| author.name.as_deref()),
        ),
        title: text(embed.title.as_deref()),
        description: text(embed.description.as_deref()),
        fields: fields(embed),
        video: video(id, embed, picture.as_ref(), named_video),
        track,
        picture,
        footer: text(
            embed
                .footer
                .as_ref()
                .and_then(|footer| footer.text.as_deref()),
        ),
    };
    let shows_something = card.title.is_some()
        || card.description.is_some()
        || card.details.quote.is_some()
        || !card.fields.is_empty()
        || card.picture.is_some()
        || card.video.is_some()
        || card.track.is_some();
    shows_something.then(|| LinkPreview::Card(Box::new(card)))
}

/// The box a card's picture or video takes within `bounds` (Embed size's, in the card's
/// column), so the row is reserved before anything loads: a provider's poster, and its player
/// in the same box, is the player's shape (16 : 9 without one) at the largest; a clip its own size, never enlarged; a picture its own size, never
/// enlarged, else 1.91 : 1 at the largest. Unknown dimensions use a fitted image or video
/// inside the reserved box so text near the edges remains visible.
#[must_use]
pub fn card_box(card: &LinkCard, bounds: MediaBounds) -> Option<MediaBox> {
    if let Some(album) = card.row_album() {
        return Some(album.album_box(bounds));
    }
    match (&card.video, &card.picture) {
        (Some(CardVideo::Provider(player)), _) => {
            let aspect = player
                .as_ref()
                .map_or(PLAYER_ASPECT, ProviderPlayer::aspect);
            Some(filled(aspect, bounds))
        }
        (Some(CardVideo::Clip { size, .. }), _) => Some(media_box(*size, bounds)),
        (None, Some(picture)) => Some(match picture.size {
            MediaSize::Unknown => MediaBox {
                fit: MediaFit::Letterbox,
                ..filled(UNSIZED_PICTURE_ASPECT, bounds)
            },
            size => media_box(size, bounds),
        }),
        (None, None) => None,
    }
}

fn filled(aspect: f32, bounds: MediaBounds) -> MediaBox {
    let (width_pt, height_pt) = largest_of_shape(aspect, bounds.sane());
    MediaBox {
        width_pt,
        height_pt,
        fit: MediaFit::Fill,
    }
}

/// The card's video: a clip the server relays, else the provider's player (the server's player
/// page, else `named`, the one the page names); a provider player off the allowlist has none.
fn video(
    embed: Uuid,
    wire: &Embed,
    poster: Option<&CardPicture>,
    named: Option<ProviderPlayer>,
) -> Option<CardVideo> {
    let Some(video) = wire.video.as_ref() else {
        return named.map(|player| CardVideo::Provider(Some(player)));
    };
    let mime = video
        .mime_type
        .as_deref()
        .map(str::trim)
        .map(str::to_ascii_lowercase)
        .filter(|mime| mime.starts_with("video/"));
    // The server sets a type only on a video it relays (`/embeds/{id}/video`); a provider's
    // player page has none.
    let Some(mime) = mime else {
        let mut player = video
            .url
            .as_deref()
            .and_then(ProviderPlayer::from_embed_address)
            .or(named);
        // oEmbed reports a suggested viewport. Its thumbnail can have an entirely
        // different aspect and the suggested pixels are not a resolution cap.
        if let Some(player) = &mut player
            && let MediaSize::Exact {
                width_px,
                height_px,
            } = size(video)
        {
            player.size = MediaSize::Shape {
                width_px,
                height_px,
            };
        }
        return Some(CardVideo::Provider(player));
    };
    let size = match size(video) {
        MediaSize::Unknown => poster.map_or(MediaSize::Unknown, |poster| poster.size),
        size => size,
    };
    Some(CardVideo::Clip {
        source: MediaSource::EmbedVideo(embed),
        size,
        mime,
    })
}

fn size(media: &EmbedMedia) -> MediaSize {
    let side = |value: Option<i64>| value.and_then(|value| u32::try_from(value).ok());
    match (side(media.width), side(media.height)) {
        (Some(width_px), Some(height_px)) => MediaSize::exact(width_px, height_px),
        _ => MediaSize::Unknown,
    }
}

fn fields(embed: &Embed) -> Vec<CardField> {
    let mut fields = embed.fields.clone().unwrap_or_default();
    // A field without a position keeps its place after the placed ones (the sort is stable).
    fields.sort_by_key(|field| field.position.unwrap_or(i64::MAX));
    fields
        .into_iter()
        .filter_map(|field| {
            Some(CardField {
                label: text(field.name.as_deref())?,
                value: text(field.value.as_deref())?,
            })
        })
        .take(MAX_FIELDS)
        .collect()
}

/// `value` trimmed, or `None` when nothing is left.
fn text(value: Option<&str>) -> Option<String> {
    value
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .map(str::to_owned)
}

/// Match a bare shared post to its canonical page only when the post path survives
/// intact. The original host and query must be used both for display and for navigation.
fn shared_link(address: &str, source: &PageLink) -> Option<PageLink> {
    let mut url = url::Url::parse(address).ok()?;
    if !url.username().is_empty() || url.password().is_some() {
        return None;
    }
    url.set_fragment(None);
    if url.as_str() == source.address {
        page_link(address)
    } else {
        None
    }
}

fn shared_post(source: &str, page: &PageLink) -> Option<PageLink> {
    let source = source.trim();
    if source == page.address || source.contains(char::is_whitespace) {
        return None;
    }
    let shared = url::Url::parse(source).ok()?;
    let canonical = url::Url::parse(&page.address).ok()?;
    let path = shared.path().trim_end_matches('/');
    if !shared.username().is_empty()
        || shared.password().is_some()
        || path != canonical.path().trim_end_matches('/')
        || path.split('/').filter(|part| !part.is_empty()).count() < 2
    {
        return None;
    }
    page_link(source)
}

fn page_link(address: &str) -> Option<PageLink> {
    let url = url::Url::parse(address.trim()).ok()?;
    if !matches!(url.scheme(), "http" | "https") {
        return None;
    }
    let host = url.host_str().filter(|host| !host.is_empty())?.to_owned();
    Some(PageLink {
        address: url.to_string(),
        host,
    })
}

#[cfg(test)]
mod tests;
