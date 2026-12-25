//! What the made-up pages of the loopback server say, one of each kind that a card is drawn for. The
//! SDK tells most kinds by a page's address, so these are shaped like those of real sites.

use papo_sdk_ui::sdk;
use papo_test_server::{VIDEO_HEIGHT_PX, VIDEO_WIDTH_PX};

use crate::{production_proof_pictures::FfiProofPicture, production_proof_seed::CREATED_AT};

/// Which page it is.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiProofLinkCard {
    /// A post of more than ten lines.
    Post,
    /// A post of one line that quotes another one.
    QuotingPost,
    /// A post with a video file of its own.
    Clip,
    /// A post in a community, with a headline.
    CommunityPost,
    /// A video at a provider, which the backend has no file of.
    Video,
    /// A track at a provider.
    Track,
    /// An article of some length.
    Article,
    /// Any other page, with four named values.
    Page,
    /// A GIF at GIPHY, whose first picture is the GIF itself.
    GiphyGif,
    /// A GIF at another provider.
    Gif,
}

/// The message's embed. `pictures` come with the IDs that the backend gave them.
pub(super) fn embed(
    card: FfiProofLinkCard,
    id: &str,
    icon_id: &str,
    pictures: &[(String, FfiProofPicture)],
) -> sdk::Embed {
    let page = page(card);
    let embed = sdk::Embed {
        id: Some(id.to_owned()),
        source_type: Some("link".into()),
        site_icon: Some(sdk::EmbedPicture {
            id: icon_id.to_owned(),
            mime_type: "image/png".into(),
            width: Some(32),
            height: Some(32),
            alt_text: None,
        }),
        thumbnail: pictures.first().map(|(_, picture)| sdk::EmbedMedia {
            mime_type: Some(picture.mime_type.clone()),
            width: Some(i64::from(picture.width_px)),
            height: Some(i64::from(picture.height_px)),
            ..sdk::EmbedMedia::default()
        }),
        created_at: Some(CREATED_AT.into()),
        ..page
    };
    match card {
        FfiProofLinkCard::Post
        | FfiProofLinkCard::QuotingPost
        | FfiProofLinkCard::CommunityPost => sdk::Embed {
            pictures: Some(pictures.iter().map(gallery_picture).collect()),
            ..embed
        },
        _ => embed,
    }
}

fn gallery_picture((id, picture): &(String, FfiProofPicture)) -> sdk::EmbedPicture {
    sdk::EmbedPicture {
        id: id.clone(),
        mime_type: picture.mime_type.clone(),
        width: Some(i64::from(picture.width_px)),
        height: Some(i64::from(picture.height_px)),
        alt_text: None,
    }
}

fn page(card: FfiProofLinkCard) -> sdk::Embed {
    match card {
        FfiProofLinkCard::Post => sdk::Embed {
            description: Some(LONG_POST.into()),
            details: Some(post_details()),
            ..post("https://x.com/harbour_notes/status/1001")
        },
        FfiProofLinkCard::QuotingPost => sdk::Embed {
            description: Some("This is the tide table we had been waiting for.".into()),
            details: Some(sdk::EmbedDetails {
                quote: Some(sdk::EmbedQuote {
                    author_name: Some("Tide Office".into()),
                    author_handle: Some("tide_office".into()),
                    text: Some("High water moves by about fifty minutes a day.".into()),
                    published_at: Some("2025-12-29T08:30:00Z".into()),
                    truncated: None,
                }),
                ..post_details()
            }),
            ..post("https://x.com/harbour_notes/status/1002")
        },
        FfiProofLinkCard::Clip => sdk::Embed {
            description: Some("The ferry leaves at last.".into()),
            details: Some(post_details()),
            video: Some(sdk::EmbedMedia {
                mime_type: Some("video/mp4".into()),
                width: Some(i64::from(VIDEO_WIDTH_PX)),
                height: Some(i64::from(VIDEO_HEIGHT_PX)),
                ..sdk::EmbedMedia::default()
            }),
            ..post("https://x.com/harbour_notes/status/1003")
        },
        FfiProofLinkCard::CommunityPost => sdk::Embed {
            provider: Some("Reddit".into()),
            site_name: Some("r/smallharbours".into()),
            url: Some("https://www.reddit.com/r/smallharbours/comments/1a2b3c/storm/".into()),
            title: Some("The old pier after the storm".into()),
            description: Some(LONG_TEXT.into()),
            author: Some(author("lanternkeeper")),
            details: Some(published()),
            ..sdk::Embed::default()
        },
        FfiProofLinkCard::Video => sdk::Embed {
            provider: Some("YouTube".into()),
            url: Some("https://www.youtube.com/watch?v=proof-video".into()),
            title: Some("How a lock lifts a boat".into()),
            description: Some("Water in, water out, and a lot of patience.".into()),
            author: Some(author("Canal Channel")),
            details: Some(sdk::EmbedDetails {
                duration_seconds: Some(754),
                ..published()
            }),
            ..sdk::Embed::default()
        },
        FfiProofLinkCard::Track => sdk::Embed {
            provider: Some("Spotify".into()),
            url: Some("https://open.spotify.com/track/000000000proof00track0".into()),
            title: Some("Low Tide".into()),
            author: Some(author("The Breakwaters")),
            details: Some(sdk::EmbedDetails {
                duration_seconds: Some(203),
                ..sdk::EmbedDetails::default()
            }),
            ..sdk::Embed::default()
        },
        FfiProofLinkCard::Article => sdk::Embed {
            site_name: Some("The Harbour Gazette".into()),
            url: Some("https://gazette.example/news/lighthouse".into()),
            title: Some("The lighthouse gets its lamp back".into()),
            description: Some(LONG_TEXT.into()),
            details: Some(sdk::EmbedDetails {
                content_type: Some("article".into()),
                word_count: Some(1_150),
                ..published()
            }),
            ..sdk::Embed::default()
        },
        FfiProofLinkCard::Page => sdk::Embed {
            site_name: Some("Harbour Register".into()),
            url: Some("https://register.example/boats/marigold".into()),
            title: Some("Marigold".into()),
            description: Some("A fishing boat of twelve metres.".into()),
            color: Some("#2f7d6b".into()),
            fields: Some(vec![
                field(0, "Built", "1962"),
                field(1, "Length", "12 m"),
                field(2, "Home port", "North Quay"),
                field(3, "State", "In the dry dock since autumn, until spring"),
            ]),
            footer: Some(sdk::EmbedFooter {
                text: Some("Entry 4711".into()),
                icon: None,
            }),
            ..sdk::Embed::default()
        },
        FfiProofLinkCard::GiphyGif => gif("https://giphy.com/gifs/harbour-wave-proofgif0001"),
        FfiProofLinkCard::Gif => gif("https://klipy.com/gifs/harbour-wave-0001"),
    }
}

fn gif(address: &str) -> sdk::Embed {
    sdk::Embed {
        fetch_method: Some("gif".into()),
        url: Some(address.into()),
        title: Some("Harbour wave".into()),
        ..sdk::Embed::default()
    }
}

fn post(address: &str) -> sdk::Embed {
    sdk::Embed {
        provider: Some("X".into()),
        url: Some(address.into()),
        title: Some("Harbour Notes (@harbour_notes)".into()),
        author: Some(author("Harbour Notes")),
        ..sdk::Embed::default()
    }
}

fn post_details() -> sdk::EmbedDetails {
    sdk::EmbedDetails {
        author_handle: Some("harbour_notes".into()),
        ..published()
    }
}

fn published() -> sdk::EmbedDetails {
    sdk::EmbedDetails {
        published_at: Some("2025-12-30T14:01:00Z".into()),
        ..sdk::EmbedDetails::default()
    }
}

/// With a picture, which is the test's `face`.
fn author(name: &str) -> sdk::EmbedAuthor {
    sdk::EmbedAuthor {
        name: Some(name.into()),
        url: None,
        media: Some(sdk::EmbedMedia {
            mime_type: Some("image/png".into()),
            width: Some(32),
            height: Some(32),
            ..sdk::EmbedMedia::default()
        }),
    }
}

fn field(position: i64, name: &str, value: &str) -> sdk::EmbedField {
    sdk::EmbedField {
        position: Some(position),
        name: Some(name.into()),
        value: Some(value.into()),
        inline: Some(true),
    }
}

/// Many lines on a phone of any width, with an address in it.
const LONG_POST: &str = "\
Seven things I learned from keeping a harbour log for a year.

1. Write down the wind before the coffee.
2. The gulls know about the fish market before you do.
3. A rope that looks fine is the one to check.
4. Nobody regrets the second fender.
5. Fog has a smell.
6. Boats have moods, and so do their owners.
7. The best days have the shortest entries.

The whole log is at https://register.example/log and I am starting the next one tomorrow.";

/// More than three lines on a phone of any width.
const LONG_TEXT: &str = "\
The wind turned after midnight and took the outer lamp with it. By the morning half the village stood \
on the quay with ropes and thermos flasks, and by the evening the lamp was back on its post, a little \
crooked and brighter than before. The council wants to straighten it in the spring, and the children \
have asked it not to.";
