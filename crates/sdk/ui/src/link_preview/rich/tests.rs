//! Presentation rules for optional enrichment and the legacy fallback.

use super::*;
use crate::{LinkPreview, preview};
use serde_json::{Value, json};

fn card(kind: &str, details: Value, extra: Value) -> LinkCard {
    let mut data = extra;
    data["id"] = Uuid::from_u128(1).to_string().into();
    data["title"] = "example".into();
    data["kind"] = kind.into();
    data["source_type"] = "link".into();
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
            "author_name":"Author", "author_handle":"handle","published_at":"time",
            "quote":{"text":"first\n\nsecond", "truncated":true},"truncated":true
        }),
        json!({
            "description":"body", "pictures":pictures(4),
            "author":{"media":{"mime_type":"image/webp","url":"https://site.invalid"}},"created_at":"revision"
        }),
    );
    assert_eq!(post.kind, CardKind::Post);
    assert_eq!(post.kind.body_lines(), 8);
    assert_eq!(LinkCard::QUOTE_LINES, 3);
    assert_eq!(post.details.author_handle.as_deref(), Some("handle"));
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
    assert!(post.opens_preview());
    assert_eq!(post.copy_text().as_deref(), Some("body\n\nfirst\n\nsecond"));
    assert!(!post.can_preview(false, false));
    assert!(post.can_preview(true, false));
    assert!(post.can_preview(false, true));
    let short = card("article", json!({"reading_minutes":7}), json!({}));
    assert_eq!(short.kind.body_lines(), 3);
    assert_eq!(short.details.reading_minutes, Some(7));
    assert!(!short.can_preview(true, true));
}

#[test]
fn galleries_reuse_album_layout_and_keep_order_and_all_viewer_sources() {
    let post = card("post", json!({}), json!({"pictures":pictures(10)}));
    assert_eq!(post.pictures.len(), 8);
    assert_eq!(post.row_album(), Some(AlbumLayout::Four { more: 4 }));
    assert_eq!(post.row_picture_count(), 4);
    assert!(post.can_preview(false, false));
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
        json!({"community":"test"}),
        json!({"pictures":pictures(2)}),
    );
    assert_eq!(community.kind.body_lines(), 3);
    assert_eq!(community.row_picture_count(), 1);
    assert_eq!(community.details.community.as_deref(), Some("test"));
    assert!(community.row_album().is_none() && community.can_preview(false, false));
    let mixed = card(
        "post",
        json!({}),
        json!({"pictures":pictures(2),"video":{"mime_type":"video/mp4"}}),
    );
    assert!(mixed.row_album().is_none() && mixed.can_preview(false, false));
}

#[test]
fn fallback_does_not_guess_by_host_or_trust_arbitrary_sources() {
    for name in ["", "future"] {
        let unknown = card(
            name,
            json!({"author_name":"ignore"}),
            json!({"url":"https://x.com/demo/status/123","pictures":pictures(5)}),
        );
        assert_eq!(unknown.kind, CardKind::Generic);
        assert_eq!(unknown.kind.body_lines(), 2);
        assert!(unknown.pictures.is_empty() && !unknown.can_preview(false, false));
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
fn counts_preserve_zero_and_player_permission_is_independent_of_kind() {
    let repo = card(
        "repository",
        json!({"language":"Go","stars":0,"license":"MIT","repository":"example/repo"}),
        json!({}),
    );
    assert_eq!(repo.details.stars, Some(0));
    assert_eq!(repo.details.license.as_deref(), Some("MIT"));
    let pr = card(
        "pull_request",
        json!({"number":4,"comments":0,"state":"merged","labels":["  ","tag"]}),
        json!({}),
    );
    assert_eq!(pr.details.state, Some(CardState::Merged));
    assert_eq!(pr.details.comments, Some(0));
    assert_eq!(pr.details.labels, ["tag"]);
    let issue = card(
        "issue",
        json!({"number":-1,"state":"unknown","comments":-1}),
        json!({}),
    );
    assert!(
        issue.details.state.is_none()
            && issue.details.number.is_none()
            && issue.details.comments.is_none()
    );
    for kind in ["track", "video"] {
        let item = card(
            kind,
            json!({"duration_seconds":80}),
            json!({"url":"https://site.invalid/movie"}),
        );
        assert_eq!(item.details.duration_seconds, Some(80));
        assert!(item.video.is_none() && item.track.is_none());
    }
}

#[test]
fn short_linked_prose_opens_without_a_disclosure_but_plain_fields_stay_inline() {
    let linked = card(
        "generic",
        json!({}),
        json!({"url":"https://site.invalid/","description":"first\n\nsecond"}),
    );
    assert!(linked.opens_preview());
    assert!(!linked.can_preview(false, false));
    assert_eq!(linked.copy_text().as_deref(), Some("first\n\nsecond"));
    let plain = card("generic", json!({}), json!({"description":"body"}));
    assert!(!plain.opens_preview());
    let only_title = card("article", json!({}), json!({"url":"https://site.invalid/"}));
    assert!(!only_title.opens_preview());
}
