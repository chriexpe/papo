//! Production timeline geometry before an image loads, plus display preference changes.

use papo_sdk::Uuid;
use papo_sdk_ui::LinkDisplay;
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
    card["fields"] = json!([]);
    let link = card["url"].as_str().unwrap().to_owned();
    runtime(
        std::iter::once(with_embeds(1, 0, &link, &json!([card]))).collect(),
        MessageLayout::default(),
    )
}

#[test]
fn the_description_sits_beside_the_reserved_tile_then_stacks_in_a_narrow_column() {
    let mut rt = portrait();
    let key = format!("media-{}-0", Uuid::from_u128(1));
    let [x, y, w, h] = rect(&rt, &key);
    let caption = rect(&rt, "-card-description");
    assert!(
        (w - 150.0).abs() < 1.0 && (h - 267.0).abs() < 1.0,
        "{w} by {h}"
    );
    assert!(
        caption[0] >= x + w + 11.9 && caption[1] < y + h,
        "{caption:?}"
    );
    assert!(rect(&rt, "-card-address")[1] >= y + h);
    rt.update(|host, _| host.media.embed_bounds.max_width_pt = 265.0);
    until_idle(&mut rt);
    let tile = rect(&rt, &key);
    assert!(rect(&rt, "-card-description")[1] >= tile[1] + tile[3]);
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
