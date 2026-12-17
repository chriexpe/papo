//! The Kotlin-facing projection uses the same limits and source identities as Rust.
use super::*;
use ui::sdk::{MediaSource, Message, Uuid};

#[test]
fn rich_snapshot_keeps_the_original_quote_and_scoped_media() {
    let id = Uuid::from_u128(2);
    let photo = Uuid::from_u128(3);
    let message: Message = serde_json::from_value(serde_json::json!({
        "embeds":[{"id":id.to_string(),"url":"https://x.com/demo/status/1","description":"body",
            "author":{"media":{"mime_type":"image/webp"}},
            "created_at":"revision",
            "details":{"quote":{"text":"quote"},"author_handle":"handle"},
            "pictures":[{"id":photo.to_string(),"mime_type":"image/png","alt_text":"alt"}]
        }]
    }))
    .unwrap();
    let previews = FfiMessage::from(&message).link_previews();
    let [FfiLinkPreview::Card { card }] = previews.as_slice() else {
        panic!("missing card")
    };
    let view = card.snapshot();
    assert_eq!(card.copy_text().as_deref(), Some("body\n\nquote"));
    assert_eq!(view.kind, FfiCardKind::Post);
    assert_eq!(
        (view.body_lines, view.quote_lines, view.row_picture_count),
        (8, 3, 1)
    );
    assert_eq!(view.details.quote.unwrap().text.as_deref(), Some("quote"));
    assert!(!card.can_preview(false, false, false) && card.can_preview(false, true, false));
    assert_eq!(view.pictures[0].alt_text.as_deref(), Some("alt"));
    assert_eq!(
        MediaSource::try_from(view.pictures[0].source.clone()).unwrap(),
        MediaSource::EmbedPicture {
            embed: id,
            picture: photo
        }
    );
    assert_eq!(
        MediaSource::try_from(view.details.avatar.unwrap()).unwrap(),
        MediaSource::EmbedAvatar {
            embed: id,
            revision: "revision".into()
        }
    );
}

#[test]
fn a_cards_addresses_are_found_as_a_messages_are_and_counted_in_utf16() {
    let found = card_web_addresses("ação https://a.example/x. and www.b.example");
    let spans: Vec<(u64, u64, &str)> = found
        .iter()
        .map(|address| (address.range.start, address.range.end, address.url.as_str()))
        .collect();
    assert_eq!(
        spans,
        [
            (5, 24, "https://a.example/x"),
            (30, 43, "https://www.b.example")
        ]
    );
}
