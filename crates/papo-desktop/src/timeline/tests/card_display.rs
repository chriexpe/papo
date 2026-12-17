//! Production timeline geometry before an image loads, plus display preference changes.

use crate::link_cards::EmbedBounds;
use papo_sdk::Uuid;
use papo_sdk_ui::{EmbedSizeSetting, LinkDisplay};
use rune::Runtime;
use serde_json::json;

use super::previews::{article, with_embeds};
use super::{Host, LocalTime, UtcOffset, element, noon_us, rect, runtime, until_idle};
use crate::design::MessageLayout;
use crate::timeline::content::Press;
use crate::timeline::content::copy::{Source, copies};

fn portrait() -> Runtime<Host> {
    let mut card = article(1);
    card["thumbnail"] = json!({"width": 720, "height": 1600, "mime_type":"image/webp"});
    card_runtime(card)
}

fn card_runtime(mut card: serde_json::Value) -> Runtime<Host> {
    card["fields"] = json!([]);
    let link = card["url"].as_str().unwrap().to_owned();
    let mut rt = runtime(
        std::iter::once(with_embeds(1, 0, &link, &json!([card]))).collect(),
        MessageLayout::default(),
    );
    set_embed_size(&mut rt, EmbedSizeSetting::Medium);
    rt
}

fn set_embed_size(rt: &mut Runtime<Host>, size: EmbedSizeSetting) {
    rt.update(move |host, _| {
        host.media.embed_bounds = EmbedBounds::new(size, f32::INFINITY, f32::INFINITY);
    });
    until_idle(rt);
}

#[test]
fn portrait_clips_follow_the_embed_height_and_keep_their_aspect_ratio() {
    let key = format!("media-{}-0", Uuid::from_u128(1));
    for (width_px, height_px, medium_pt, custom_pt) in [
        (720, 1280, 253.0, 216.0),
        (720, 1080, 300.0, 256.0),
        (720, 960, 338.0, 288.0),
    ] {
        let mut card = article(1);
        card["video"] = json!({"width":width_px, "height":height_px, "mime_type":"video/mp4"});
        let mut rt = card_runtime(card);
        let [_, _, w, h] = rect(&rt, &key);
        assert!(
            (w - medium_pt).abs() < 1.0 && (h - 450.0).abs() < 1.0,
            "{w} by {h}"
        );
        set_embed_size(&mut rt, EmbedSizeSetting::Large);
        let [_, _, large_w, large_h] = rect(&rt, &key);
        assert!((w - large_w).abs() < 1.0 && (h - large_h).abs() < 1.0);
        set_embed_size(&mut rt, EmbedSizeSetting::custom(512, 384));
        let [x, _, w, h] = rect(&rt, &key);
        assert!(
            (w - custom_pt).abs() < 1.0 && (h - 384.0).abs() < 1.0,
            "{w} by {h}"
        );
        assert!(rect(&rt, "-card-description")[0] > x + w);
    }
}

#[test]
fn only_medium_portraits_borrow_the_larger_preset() {
    let key = format!("media-{}-0", Uuid::from_u128(1));
    let mut rt = portrait();
    // The same slider values as Medium must still be honored as Custom.
    set_embed_size(&mut rt, EmbedSizeSetting::custom(448, 336));
    assert!((rect(&rt, &key)[3] - 336.0).abs() < 1.0);
    set_embed_size(&mut rt, EmbedSizeSetting::Small);
    assert!((rect(&rt, &key)[3] - 240.0).abs() < 1.0);

    let mut card = article(1);
    card["video"] = json!({"width":1280, "height":720, "mime_type":"video/mp4"});
    let mut rt = card_runtime(card);
    let medium_pt = rect(&rt, &key)[2];
    set_embed_size(&mut rt, EmbedSizeSetting::Large);
    assert!(rect(&rt, &key)[2] > medium_pt);
}

#[test]
fn the_description_sits_beside_the_reserved_tile_then_stacks_in_a_narrow_column() {
    let mut rt = portrait();
    let key = format!("media-{}-0", Uuid::from_u128(1));
    let [x, y, w, h] = rect(&rt, &key);
    let caption = rect(&rt, "-card-description");
    assert!(
        (w - 253.0).abs() < 1.0 && (h - 450.0).abs() < 1.0,
        "{w} by {h}"
    );
    assert!(
        caption[0] >= x + w + 11.9 && caption[1] < y + h,
        "{caption:?}"
    );
    assert!(rect(&rt, "-card-address")[1] >= y + h);
    rt.update(|host, _| {
        host.media.embed_bounds = EmbedBounds::new(EmbedSizeSetting::Medium, 265.0, 320.0);
    });
    until_idle(&mut rt);
    let tile = rect(&rt, &key);
    assert!((tile[3] - 320.0).abs() < 1.0);
    assert!(rect(&rt, "-card-description")[1] >= tile[1] + tile[3]);
}

#[test]
fn a_posts_own_portrait_follows_its_text_and_precedes_the_quote() {
    let mut card = article(1);
    card["url"] = json!("https://x.com/demo/status/456");
    card["author"] = json!({"name":"Post author"});
    card["details"] = json!({"quote":{"text":"Quoted post"}});
    card["pictures"] = json!([{
        "id": Uuid::from_u128(33).to_string(),
        "width": 720, "height": 960, "mime_type": "image/webp"
    }]);
    let rt = card_runtime(card);
    let text_rect = |words: &str| {
        rt.elements()
            .into_iter()
            .find(|item| item.text.as_deref() == Some(words))
            .unwrap()
            .rect
    };
    let author = text_rect("Post author");
    let body = rect(&rt, "-card-description");
    let index = crate::link_cards::gallery_position(0, 0);
    let photo = rect(&rt, &format!("media-{}-{index}", Uuid::from_u128(1)));
    let quote = text_rect("Quoted post");
    assert!(body[1] >= author[1] + author[3]);
    assert!(photo[1] >= body[1] + body[3]);
    assert!(quote[1] >= photo[1] + photo[3]);
}

#[test]
fn a_standalone_address_moves_with_the_preference_and_opens_the_page() {
    let mut rt = portrait();
    let [x, y, w, h] = rect(&rt, "-card-address");
    let address = "https://camelot.example/papers/swallow";
    assert!(super::find_part(&rt, 1, "t0").is_none());
    rt.pointer_down(x + w / 2.0, y + h / 2.0);
    rt.pointer_up(x + w / 2.0, y + h / 2.0);
    until_idle(&mut rt);
    assert_eq!(
        rt.state.presses.last(),
        Some(&(Uuid::from_u128(1), Press::Url(address.into()))),
        "address rect {x} {y} {w} {h}, controls {:?}",
        rt.state.controls
    );
    rt.secondary_down(x + w / 2.0, y + h / 2.0);
    rt.secondary_up(x + w / 2.0, y + h / 2.0);
    until_idle(&mut rt);
    assert!(rt.state.controls.contains(&"link-menu"));
    rt.update(|host, _| host.media.link_display = LinkDisplay::OneLine);
    until_idle(&mut rt);
    assert!(element(&rt, "-card-address").is_none());
    assert!(super::find_part(&rt, 1, "t0").is_some());
    rt.update(|host, _| {
        host.media.link_display = LinkDisplay::InCard;
        host.media.previews = false;
    });
    until_idle(&mut rt);
    assert!(super::find_part(&rt, 1, "t0").is_some());
    assert!(element(&rt, "-card").is_none());
}

#[test]
fn copying_the_message_keeps_the_link_even_when_only_the_card_is_drawn() {
    let rt = portrait();
    let source = Source {
        items: rt.state.open.items.clone(),
        resources: None,
        revealed: imbl::HashMap::new(),
        jumbo: true,
        display: LinkDisplay::InCard,
        time: LocalTime::fixed(UtcOffset::from_seconds_east(0).unwrap(), noon_us),
        today: 0,
    };
    let copied = copies(&source, Uuid::from_u128(1)).unwrap();
    let page = "https://camelot.example/papers/swallow";
    assert_eq!(copied.text, page);
    assert_eq!(copied.markdown, page);
    assert_eq!(copied.links, [page]);
}
