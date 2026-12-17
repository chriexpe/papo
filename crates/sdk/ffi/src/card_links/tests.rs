//! The Kotlin-facing link display and tile give the same answers as Rust.
use super::*;
use crate::content::{FfiBlock, FfiInline, parse_message_content};
use crate::link_previews::FfiLinkPreview;
use ui::sdk::{Message, Uuid};

const LINK: &str = "https://fixvx.com/someone/status/1234567890123456789";

fn message(text: &str) -> Arc<FfiMessage> {
    let message: Message = serde_json::from_value(serde_json::json!({
        "content": text,
        "embeds":[{"id":Uuid::from_u128(5).to_string(),"source_type":"link","fetch_method":"opengraph",
            "url":"https://x.com/someone/status/1234567890123456789","source_url":LINK,
            "title":"A post","thumbnail":{"mime_type":"image/webp","width":720,"height":1280}}]
    }))
    .unwrap();
    Arc::new(FfiMessage::from(&message))
}

#[test]
fn a_link_alone_on_its_line_gives_way_or_takes_one_line() {
    let text = format!("look\n{LINK}");
    let message = message(&text);
    let content = parse_message_content(&text);

    let in_card = content
        .card_link_blocks(&message, FfiCardLinkSetting::InCard)
        .unwrap();
    let [FfiBlock::Paragraph { inlines }] = in_card.as_slice() else {
        panic!("one paragraph");
    };
    assert!(matches!(inlines.as_slice(), [FfiInline::Text { text, .. }] if text == "look"));

    let one_line = content
        .card_link_blocks(&message, FfiCardLinkSetting::OneLine)
        .unwrap();
    let [FfiBlock::Paragraph { inlines }] = one_line.as_slice() else {
        panic!("one paragraph");
    };
    assert!(matches!(
        inlines.as_slice(),
        [_, FfiInline::LineBreak, FfiInline::LinkLine { link, .. }] if link == LINK
    ));
    assert!(
        content
            .card_link_blocks(&message, FfiCardLinkSetting::Whole)
            .is_none()
    );
}

#[test]
fn the_card_carries_its_source_address_and_portrait_tile() {
    let message = message(LINK);
    let previews = message.link_previews();
    let [FfiLinkPreview::Card { card }] = previews.as_slice() else {
        panic!("one card");
    };
    assert_eq!(card.snapshot().source.unwrap().host, "fixvx.com");
    let address = card.address(FfiCardLinkSetting::InCard).unwrap();
    assert_eq!(
        (address.host.as_str(), address.address.as_str()),
        ("fixvx.com", LINK)
    );
    assert!(card.address(FfiCardLinkSetting::OneLine).is_none());

    let bounds = FfiMediaBounds {
        max_width_pt: 448.0,
        max_height_pt: 336.0,
    };
    let tile = card.tile_box(135.0, bounds).unwrap().unwrap();
    assert_eq!((tile.width_pt, tile.height_pt), (135.0, 240.0));
    assert!(tile_beside(300.0, 135.0, 10.0) && !tile_beside(200.0, 135.0, 10.0));
    assert_eq!(tile_max_body_lines(), 8);
}
