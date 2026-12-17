//! Links that have a card in the conversation (`papo-link-cards-design.md` §2.1, §4.8): a
//! link alone on its line gives way to its card, which ends with the link's real host; One
//! line keeps it to a line; Whole draws it as written; Copy text still copies it; a tall
//! picture is a tile beside the card's text, and the card is as tall as the tile.

use std::sync::Arc;

use papo_sdk::{Message, Uuid};
use papo_sdk_ui::message_content::MessageContent;
use papo_sdk_ui::{CardLinkSetting, TimelineItem};
use rune::Runtime;
use serde_json::{Value, json};

use super::{Host, runtime, until_idle};
use crate::design::MessageLayout;
use crate::timeline::rows::message_key;

const TYPED: &str = "https://fixvx.com/someone/status/1234567890123456789";

/// Message `id` saying `body`, with `embeds` (wire JSON).
fn with_embeds(id: u128, body: &str, embeds: &Value) -> Arc<TimelineItem> {
    let id = Uuid::from_u128(id);
    let wire = json!({
        "id": id.to_string(),
        "author_id": "ana",
        "content": body,
        "created_at": "2026-12-17T14:00:00Z",
        "embeds": embeds.clone(),
    });
    let message: Message = serde_json::from_value(wire).unwrap();
    Arc::new(TimelineItem::Message {
        reply: None,
        pending: None,
        id,
        message: Arc::new(message),
        content: Arc::new(MessageContent::parse(body)),
    })
}

/// A post's card for [`TYPED`], whose page names the canonical x.com address, with a picture
/// `width` by `height`.
fn post(width: u32, height: u32) -> Value {
    json!({
        "id": Uuid::from_u128(6_000).to_string(),
        "source_type": "link",
        "fetch_method": "opengraph",
        "provider": "X",
        "url": "https://x.com/someone/status/1234567890123456789",
        "source_url": TYPED,
        "title": "Someone (@someone)",
        "description": "A short post.",
        "thumbnail": {"mime_type": "image/webp", "width": width, "height": height},
    })
}

fn card_key(id: u128, suffix: &str) -> String {
    format!("media-{}-0-card{suffix}", Uuid::from_u128(id))
}

fn height(rt: &Runtime<Host>, key: &str) -> f32 {
    rt.presented(key).map(|(rect, _)| rect[3]).unwrap()
}

fn set_card_links(rt: &mut Runtime<Host>, setting: CardLinkSetting) {
    rt.update(move |host, _tx| host.media.card_links = setting);
    until_idle(rt);
}

#[test]
fn in_the_card_the_link_line_gives_way_and_the_card_ends_with_its_real_host() {
    let body = format!("look at this\n{TYPED}");
    let mut rt = runtime(
        std::iter::once(with_embeds(1, &body, &json!([post(1600, 900)]))).collect(),
        MessageLayout::default(),
    );
    let spoken = rt.accessibility_json().to_string();
    assert!(spoken.contains("Open fixvx.com"), "{spoken}");
    assert!(!spoken.contains(TYPED), "the link line gave way: {spoken}");
    assert!(rt.presented(&card_key(1, "-address")).is_some());
    let in_card = height(&rt, &message_key(Uuid::from_u128(1)));

    set_card_links(&mut rt, CardLinkSetting::Whole);
    let spoken = rt.accessibility_json().to_string();
    assert!(spoken.contains(TYPED), "drawn whole: {spoken}");
    assert!(rt.presented(&card_key(1, "-address")).is_none());
    assert!(!spoken.contains("Open fixvx.com"));
    let whole = height(&rt, &message_key(Uuid::from_u128(1)));
    assert!(in_card.is_finite() && whole.is_finite());
}

#[test]
fn one_line_keeps_a_long_link_to_one_line() {
    let long = format!("{TYPED}?{}", "tracking=parameter&".repeat(12));
    let mut embed = post(1600, 900);
    embed["source_url"] = json!(long);
    let body = format!("look\n{long}");
    let mut rt = runtime(
        std::iter::once(with_embeds(1, &body, &json!([embed]))).collect(),
        MessageLayout::default(),
    );
    set_card_links(&mut rt, CardLinkSetting::Whole);
    let whole = height(&rt, &message_key(Uuid::from_u128(1)));
    set_card_links(&mut rt, CardLinkSetting::OneLine);
    let one_line = height(&rt, &message_key(Uuid::from_u128(1)));
    assert!(
        one_line + 15.0 < whole,
        "the address takes one line: {one_line} vs {whole}"
    );
}

#[test]
fn copy_text_still_copies_a_link_that_gave_way() {
    let body = format!("look at this\n{TYPED}");
    let rt = runtime(
        std::iter::once(with_embeds(1, &body, &json!([post(1600, 900)]))).collect(),
        MessageLayout::default(),
    );
    let source = crate::timeline::content::copy::Source {
        items: rt.state.open.items.clone(),
        resources: None,
        revealed: imbl::HashMap::new(),
        jumbo: true,
        card_links: Some(CardLinkSetting::InCard),
        time: crate::timeline::local_time::LocalTime::fixed(
            papo_sdk_ui::UtcOffset::default(),
            || 0,
        ),
        today: 0,
    };
    let copies = crate::timeline::content::copy::copies(&source, Uuid::from_u128(1)).unwrap();
    assert_eq!(copies.text, body);
    assert_eq!(copies.links, [TYPED]);
}

#[test]
fn a_tall_picture_is_a_tile_and_the_card_is_as_tall_as_it() {
    let mut rt = runtime(
        std::iter::once(with_embeds(1, "a reel", &json!([post(720, 1280)]))).collect(),
        MessageLayout::default(),
    );
    until_idle(&mut rt);
    // 150 wide at Medium; 720 × 1280 is 9 : 16, so 267 tall.
    let tile = rt
        .presented(&format!("media-{}-0", Uuid::from_u128(1)))
        .map(|(rect, _)| (rect[2], rect[3]))
        .unwrap();
    assert_eq!(tile, (150.0, 267.0));
    // Under In the card every card ends with its address, under the tile.
    let card = height(&rt, &card_key(1, ""));
    let address = height(&rt, &card_key(1, "-address"));
    let gap = card - 267.0 - address;
    assert!(
        (0.0..=8.0).contains(&gap),
        "the card is the tile and its address line: {card}"
    );
}

#[test]
fn a_long_post_beside_its_tile_keeps_the_card_the_tiles_height() {
    let mut embed = post(720, 1280);
    embed["description"] = json!("A post that runs long. ".repeat(40));
    let mut rt = runtime(
        std::iter::once(with_embeds(1, "a reel", &json!([embed]))).collect(),
        MessageLayout::default(),
    );
    until_idle(&mut rt);
    let card = height(&rt, &card_key(1, ""));
    let address = height(&rt, &card_key(1, "-address"));
    let gap = card - 267.0 - address;
    assert!(
        (0.0..=8.0).contains(&gap),
        "the text stops where the tile does: {card}"
    );
    assert!(
        rt.accessibility_json().to_string().contains("Read more"),
        "the cut text offers the rest"
    );
}
