//! Card presentation never mutates the source and uses only pre-load dimensions.

use super::*;
use crate::preview;
use papo_sdk::{Embed, EmbedMedia, Uuid};

const PAGE: &str = "https://proxy.example:8080/a-long-path-that-needs-shortening";

fn embed(n: u128, page: &str) -> Embed {
    Embed {
        id: Some(Uuid::from_u128(n).to_string()),
        provider: Some("Publisher".into()),
        url: Some(page.to_owned()),
        title: Some("Title".into()),
        ..Default::default()
    }
}

fn message() -> Message {
    Message {
        embeds: Some(vec![embed(1, PAGE)]),
        ..Default::default()
    }
}

#[test]
fn only_visible_cards_replace_whole_lines_and_keep_the_source_intact() {
    let text = MessageContent::parse(&format!("before\n  {PAGE}  \nafter"));
    let original = text.clone();
    assert!(
        LinkDisplay::InCard
            .text(&Message::default(), &text)
            .is_none()
    );
    assert!(LinkDisplay::Whole.text(&message(), &text).is_none());
    let one = LinkDisplay::OneLine.text(&message(), &text).unwrap();
    assert_eq!(one.single_lines, [1]);
    assert_eq!(one.content.blocks.len(), 3);
    let hidden = LinkDisplay::InCard.text(&message(), &text).unwrap();
    assert_eq!(hidden.content, MessageContent::parse("before\nafter"));
    assert_eq!(text, original);
}

#[test]
fn a_fourth_link_and_a_markdown_label_survive() {
    let addresses: Vec<_> = (1..=4)
        .map(|n| format!("https://site.example/{n}"))
        .collect();
    let message = Message {
        embeds: Some(
            addresses
                .iter()
                .zip(1..)
                .map(|(url, n)| embed(n, url))
                .collect(),
        ),
        ..Default::default()
    };
    let text = MessageContent::parse(&addresses.join("\n"));
    let hidden = LinkDisplay::InCard.text(&message, &text).unwrap();
    assert_eq!(hidden.content, MessageContent::parse(&addresses[3]));
    let label = MessageContent::parse("[read](https://site.example/1)");
    assert_eq!(
        LinkDisplay::InCard.text(&message, &label).unwrap().content,
        label
    );
}

#[test]
fn inline_cuts_only_the_suffix_and_keeps_the_actual_target() {
    let text = MessageContent::parse(&format!("see {PAGE} here"));
    for display in [LinkDisplay::OneLine, LinkDisplay::InCard] {
        let shown = display.text(&message(), &text).unwrap();
        let Block::Paragraph(parts) = &shown.content.blocks[0] else {
            panic!()
        };
        let Inline::Text { text, link, .. } = &parts[1] else {
            panic!()
        };
        assert_eq!(link.as_deref(), Some(PAGE));
        assert_eq!(text, "proxy.example:8080/a-long-path-that-n…");
    }
    let LinkPreview::Card(card) = preview(&embed(1, PAGE)).unwrap() else {
        panic!()
    };
    let line = LinkDisplay::InCard.address(&card).unwrap();
    assert_eq!(line.host, "proxy.example");
    assert_eq!(line.rest, ":8080/a-long-path-that-needs-shortening");
    assert!(LinkDisplay::OneLine.address(&card).is_none());
}

#[test]
fn only_pronounced_portraits_get_a_tile_and_very_tall_ones_crop() {
    let mut wire = embed(1, PAGE);
    let bounds = MediaBounds {
        max_width_pt: 135.0,
        max_height_pt: 480.0,
    };
    for (width, height, expected) in [
        (400, 500, None),
        (300, 400, Some(180.0)),
        (360, 900, Some(240.0)),
        (45, 100, Some(80.0)),
        (0, 500, None),
        (400, 400, None),
    ] {
        wire.image = Some(EmbedMedia {
            mime_type: Some("image/webp".into()),
            width: Some(width),
            height: Some(height),
            ..Default::default()
        });
        let LinkPreview::Card(mut card) = preview(&wire).unwrap() else {
            panic!()
        };
        assert_eq!(
            portrait_tile(&card, bounds).map(|item| item.height_pt),
            expected
        );
        card.video = Some(CardVideo::Provider(None));
        assert_eq!(portrait_tile(&card, bounds), None);
    }
    wire.video = Some(EmbedMedia {
        mime_type: Some("video/mp4".into()),
        width: Some(720),
        height: Some(1280),
        ..Default::default()
    });
    let LinkPreview::Card(card) = preview(&wire).unwrap() else {
        panic!()
    };
    assert_eq!(
        portrait_tile(&card, bounds).map(|item| item.height_pt),
        Some(240.0)
    );
    let mut quoted = card;
    quoted.details.media_from_quote = true;
    assert_eq!(portrait_tile(&quoted, bounds), None);
}

#[test]
fn a_proxied_post_uses_the_shared_host_and_query_once() {
    let shared = "https://proxy.example/reel/abc123/?ref=abc==";
    let mut post = embed(1, "https://publisher.example/reel/abc123");
    post.source_type = Some("link".into());
    let mut message = Message {
        content: Some(shared.into()),
        embeds: Some(vec![post]),
        ..Default::default()
    };
    let text = MessageContent::parse(shared);
    let shown = LinkDisplay::InCard.text(&message, &text).unwrap();
    assert_eq!(shown.content, MessageContent::default());
    let LinkPreview::Card(card) = link_previews(&message).remove(0) else {
        panic!()
    };
    assert_eq!(
        LinkDisplay::InCard.address(&card).unwrap().host,
        "proxy.example"
    );
    assert_eq!(card.page.unwrap().address, shared);

    for source in [
        "https://proxy.example/reel/another",
        "https://a.example/reel/abc123/\nhttps://b.example/reel/abc123/",
    ] {
        message.content = Some(source.into());
        let text = MessageContent::parse(source);
        assert_eq!(
            LinkDisplay::InCard.text(&message, &text).unwrap().content,
            text
        );
    }
}

#[test]
fn single_gallery_photos_use_their_own_shape_and_albums_keep_the_grid() {
    let mut wire = embed(1, "https://x.com/demo/status/456");
    wire.source_type = Some("link".into());
    let photo = |id| papo_sdk::EmbedPicture {
        id: Uuid::from_u128(id).to_string(),
        mime_type: "image/webp".into(),
        width: Some(720),
        height: Some(1280),
        ..Default::default()
    };
    for count in 1..=2 {
        wire.pictures = Some((1..=count).map(photo).collect());
        let LinkPreview::Card(card) = preview(&wire).unwrap() else {
            panic!()
        };
        assert_eq!(card.portrait_size().is_some(), count == 1);
    }
}

#[test]
fn a_quote_keeps_the_posts_own_portrait_in_the_normal_media_slot() {
    let mut wire = embed(1, "https://x.com/demo/status/456");
    wire.source_type = Some("link".into());
    wire.image = Some(EmbedMedia {
        mime_type: Some("image/webp".into()),
        width: Some(720),
        height: Some(960),
        ..Default::default()
    });
    let LinkPreview::Card(mut post) = preview(&wire).unwrap() else {
        panic!()
    };
    let bounds = MediaBounds {
        max_width_pt: 448.0,
        max_height_pt: 336.0,
    };
    assert!(portrait_tile(&post, bounds).is_some());
    post.details.quote = Some(crate::CardQuote {
        text: Some("Quoted post".into()),
        ..Default::default()
    });
    assert!(portrait_tile(&post, bounds).is_none());
    post.details.quote = None;
    post.fields.push(crate::CardField {
        label: "Author".into(),
        value: "Quoted post".into(),
    });
    assert!(portrait_tile(&post, bounds).is_none());
}

#[test]
fn source_links_match_across_redirects_without_losing_fragments() {
    let mut post = embed(1, "https://site.example/article");
    post.source_type = Some("link".into());
    post.source_url = Some("https://short.example/go".into());
    let raw = "https://short.example/go#part";
    let message = Message {
        content: Some(format!("{raw}\n{PAGE}")),
        embeds: Some(vec![post, embed(2, PAGE)]),
        ..Default::default()
    };
    let previews = link_previews(&message);
    assert_eq!(previews[0].page().unwrap().address, raw);
    let tree = MessageContent::parse(message.content.as_deref().unwrap());
    let shown = LinkDisplay::InCard.text(&message, &tree).unwrap();
    assert_eq!(shown.content, MessageContent::default());
    for content in [format!("read {raw}."), format!("({raw})")] {
        let punctuated = Message {
            content: Some(content),
            ..message.clone()
        };
        assert_eq!(link_previews(&punctuated)[0].page().unwrap().address, raw);
    }
}

#[test]
fn a_provider_uses_the_advertised_viewport_even_when_its_poster_disagrees() {
    const SHORT: &str = "https://www.youtube.com/shorts/abcdefghijk";
    const PLAYER: &str = "https://www.youtube.com/embed/abcdefghijk";
    const POST: &str = "https://www.tiktok.com/@example/video/1234567890123456789";
    let bounds = MediaBounds {
        max_width_pt: 240.0,
        max_height_pt: 360.0,
    };
    let mut wire = embed(1, SHORT);
    wire.thumbnail = Some(EmbedMedia {
        mime_type: Some("image/jpeg".into()),
        width: Some(480),
        height: Some(360),
        ..Default::default()
    });
    for (page, address, [width, height], expected, portrait) in [
        (SHORT, Some(PLAYER), [100, 150], [240.0, 360.0], true),
        (SHORT, None, [200, 100], [240.0, 120.0], false),
        (POST, None, [100, 240], [150.0, 360.0], true),
        (POST, None, [100, 0], [240.0, 135.0], false),
    ] {
        wire.url = Some(page.into());
        wire.video = Some(EmbedMedia {
            url: address.map(str::to_owned),
            width: Some(width),
            height: Some(height),
            ..Default::default()
        });
        let LinkPreview::Card(card) = preview(&wire).unwrap() else {
            panic!()
        };
        let Some(CardVideo::Provider(Some(player))) = &card.video else {
            panic!()
        };
        let original = crate::ProviderPlayer::from_page_address(page).unwrap();
        assert!(player.same_source(&original));
        let other =
            crate::ProviderPlayer::from_page_address("https://youtu.be/aaaaaaaaaaa").unwrap();
        assert!(!player.same_source(&other));
        let full = crate::card_box(&card, bounds).unwrap();
        assert_eq!([full.width_pt, full.height_pt], expected);
        assert_eq!(portrait_tile(&card, bounds), portrait.then_some(full));
    }
}
