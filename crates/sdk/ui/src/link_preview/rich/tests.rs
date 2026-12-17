//! Presentation rules for page classification and optional enrichment.

use super::*;
use crate::{LinkPreview, preview};
use serde_json::{Value, json};

fn card(kind: &str, details: Value, extra: Value) -> LinkCard {
    let mut data = extra;
    data["id"] = Uuid::from_u128(1).to_string().into();
    data["title"] = "example".into();
    match kind {
        "post" => data["url"] = "https://x.com/demo/status/123".into(),
        "community_post" => data["url"] = "https://reddit.com/r/test/comments/abc/".into(),
        _ => {}
    }
    if data["source_type"].is_null() {
        data["source_type"] = "link".into();
    }
    data["details"] = details;
    let LinkPreview::Card(result) = preview(&serde_json::from_value(data).unwrap()).unwrap() else {
        panic!("expected card")
    };
    *result
}

fn pictures(count: u128) -> Value {
    Value::Array(
        (10..10 + count)
            .map(|n| {
                json!({
                    "id":Uuid::from_u128(n).to_string(),"mime_type":"image/webp",
                    "width":640,"height":320,"alt_text":"alternative"
                })
            })
            .collect(),
    )
}

#[test]
fn a_preview_requires_more_available_text_or_photos() {
    let post = card(
        "post",
        json!({
            "author_handle":"handle","published_at":"time",
            "quote":{"text":"first\n\nsecond", "truncated":true},"truncated":true
        }),
        json!({
            "description":"body", "pictures":pictures(4),
            "author":{"name":"Author","media":{"mime_type":"image/webp","url":"https://site.invalid"}},"created_at":"revision"
        }),
    );
    assert_eq!(post.kind, CardKind::Post);
    assert_eq!(post.details.author_name.as_deref(), Some("Author"));
    assert_eq!(post.kind.body_lines(), 8);
    assert_eq!(LinkCard::QUOTE_LINES, 3);
    assert_eq!(post.details.author_handle.as_deref(), Some("@handle"));
    assert_eq!(
        post.details.avatar,
        Some(MediaSource::EmbedAvatar {
            embed: Uuid::from_u128(1),
            revision: "revision".into()
        })
    );
    assert!(post.details.truncated);
    assert_eq!(
        post.details.quote.as_ref().unwrap().text.as_deref(),
        Some("first\n\nsecond")
    );
    assert_eq!(post.copy_text().as_deref(), Some("body\n\nfirst\n\nsecond"));
    assert!(!post.can_preview(false, false, false));
    assert!(post.can_preview(true, false, false));
    assert!(post.can_preview(false, true, false));
    let short = card(
        "article",
        json!({"content_type":"article","word_count":1201}),
        json!({}),
    );
    assert_eq!(short.kind.body_lines(), 3);
    assert_eq!(short.details.reading_minutes, Some(7));
    assert!(!short.can_preview(true, true, false));
}

#[test]
fn field_overflow_opens_the_reader_only_for_fields_on_display() {
    let fields = json!({"fields":[{"name":"author","value":"quoted text"}]});
    let plain = card("post", json!({}), fields.clone());
    assert!(!plain.can_preview(false, false, false));
    assert!(plain.can_preview(false, false, true));
    let quoted = card("post", json!({"quote":{"text":"quote"}}), fields);
    assert!(!quoted.can_preview(false, false, true));
}

#[test]
fn galleries_reuse_album_layout_and_keep_order_and_all_viewer_sources() {
    let post = card("post", json!({}), json!({"pictures":pictures(10)}));
    assert_eq!(post.pictures.len(), 8);
    assert_eq!(post.row_album(), Some(AlbumLayout::Four { more: 4 }));
    assert_eq!(post.row_picture_count(), 4);
    assert!(post.can_preview(false, false, false));
    assert_eq!(
        post.pictures[7].source,
        MediaSource::EmbedPicture {
            embed: Uuid::from_u128(1),
            picture: Uuid::from_u128(17)
        }
    );
    assert_eq!(post.pictures[0].size, MediaSize::exact(640, 320));
    assert_eq!(post.pictures[0].alt_text.as_deref(), Some("alternative"));
    let community = card(
        "community_post",
        json!({}),
        json!({"site_name":"r/test","pictures":pictures(2)}),
    );
    assert_eq!(community.kind.body_lines(), 3);
    assert_eq!(community.row_picture_count(), 1);
    assert_eq!(community.details.community.as_deref(), Some("r/test"));
    assert!(community.row_album().is_none() && community.can_preview(false, false, false));
    let mixed = card(
        "post",
        json!({}),
        json!({"pictures":pictures(2),"video":{"mime_type":"video/mp4"}}),
    );
    assert!(mixed.row_album().is_none() && !mixed.can_preview(false, false, false));
}

#[test]
fn fallback_does_not_guess_by_host_or_trust_arbitrary_sources() {
    for name in ["", "future"] {
        let unknown = card(
            name,
            json!({"content_type":name}),
            json!({"url":"https://x.com.invalid/demo/status/123","pictures":pictures(5)}),
        );
        assert_eq!(unknown.kind, CardKind::Generic);
        assert_eq!(unknown.kind.body_lines(), 2);
        assert!(unknown.pictures.is_empty() && !unknown.can_preview(false, false, false));
    }
    let id = Uuid::from_u128(10).to_string();
    let post = card(
        "post",
        json!({}),
        json!({"pictures":[
        {"id":"invalid","mime_type":"image/png"},
        {"id":id,"mime_type":"text/html"},
        {"id":id,"mime_type":"image/png","width":-1,"height":22},
        {"id":id,"mime_type":"image/png"}]}),
    );
    assert_eq!(post.pictures.len(), 1);
    assert_eq!(post.pictures[0].size, MediaSize::Unknown);
}

#[test]
fn pages_use_their_existing_metadata_without_enrichment() {
    for (url, kind) in [
        ("https://x.com/demo/status/123", CardKind::Post),
        ("https://mobile.twitter.com/demo/status/123", CardKind::Post),
        (
            "https://www.reddit.com/r/demo/comments/a1/name",
            CardKind::CommunityPost,
        ),
        ("https://youtu.be/dQw4w9WgXcQ", CardKind::Video),
        (
            "https://open.spotify.com/track/1234567890123456789012",
            CardKind::Track,
        ),
        ("https://x.com/demo", CardKind::Generic),
    ] {
        let item = card("", Value::Null, json!({"url":url,"description":"body"}));
        assert_eq!(item.kind, kind, "{url}");
        assert!(item.can_preview(true, false, false));
    }
}

#[test]
fn generated_image_opens_the_reader_even_with_a_short_description() {
    let item = card(
        "",
        Value::Null,
        json!({"url":"https://github.com/example/project","description":"summary",
        "thumbnail":{"width":1024,"height":512,"mime_type":"image/webp"}}),
    );
    assert_eq!(item.kind, CardKind::Generic);
    assert!(item.can_preview(false, false, false));
    assert_eq!(item.copy_text().as_deref(), Some("summary"));
    assert_eq!(item.picture.unwrap().size, MediaSize::exact(1024, 512));
}

#[test]
fn custom_embeds_keep_their_title_and_do_not_inherit_page_actions() {
    for url in [
        "https://github.com/example/project",
        "https://x.com/example/status/123",
    ] {
        let item = card(
            "",
            json!({"content_type":"article"}),
            json!({"source_type":"custom","url":url,
            "thumbnail":{"mime_type":"image/webp"}}),
        );
        assert_eq!(item.kind, CardKind::Generic);
        assert!(!item.can_preview(false, false, false));
    }
}

#[test]
fn content_types_do_not_grant_player_permission() {
    for kind in ["music.song", "video"] {
        let item = card(
            kind,
            json!({"content_type":kind,"duration_seconds":80}),
            json!({"url":"https://site.invalid/movie"}),
        );
        assert_eq!(item.details.duration_seconds, Some(80));
        assert!(item.video.is_none() && item.track.is_none());
    }
}

#[test]
fn a_card_offers_the_preview_only_when_its_row_cut_something() {
    let linked = card(
        "generic",
        json!({}),
        json!({"url":"https://site.invalid/","description":"first\n\nsecond"}),
    );
    assert!(!linked.can_preview(false, false, false));
    assert_eq!(linked.copy_text().as_deref(), Some("first\n\nsecond"));
    assert!(linked.can_preview(true, false, false));
    let only_title = card("article", json!({}), json!({"url":"https://site.invalid/"}));
    assert!(!only_title.can_preview(true, true, false));
}

#[test]
fn site_icons_use_the_picture_relay_without_creating_a_gallery() {
    let mut data = json!({"site_icon":pictures(1)[0]});
    let article = card("article", Value::Null, data.clone());
    assert!(article.pictures.is_empty() && article.picture.is_none());
    assert_eq!(
        article.details.site_icon,
        Some(MediaSource::EmbedPicture {
            embed: Uuid::from_u128(1),
            picture: Uuid::from_u128(10),
        })
    );
    data["site_icon"]["mime_type"] = "text/html".into();
    assert!(
        card("article", Value::Null, data)
            .details
            .site_icon
            .is_none()
    );
}
