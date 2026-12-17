//! Read more and Quick Preview (`papo-link-cards-design.md` §2, §3), headless: a card offers
//! them only when its row cuts something; the preview opens beside the card, names itself,
//! holds the whole text, and closes on Escape (the keyboard back on the message), on Close
//! and on a press outside; a card's kind draws its own parts.

use std::sync::Arc;

use papo_sdk::Message;
use papo_sdk_ui::TimelineItem;
use papo_sdk_ui::message_content::MessageContent;
use rune::{Key, Runtime};
use serde_json::{Value, json};

use super::emoji_suggestions::click_with_pointer;
use super::players::{embed_id, settle};
use super::replying::{conversation, message_id};
use super::{Shell, press};
use crate::timeline::rows::message_part_key;

/// A post's text long enough to pass eight lines at any card width.
fn long_text() -> String {
    (1..=14)
        .map(|n| format!("Paragraph {n} of the post, long enough to wrap once on its own."))
        .collect::<Vec<_>>()
        .join("\n")
}

/// The conversation with message 3 linking a page whose embed is `embed` (its id and url
/// added).
fn with_embed(mut embed: Value) -> Runtime<Shell> {
    let url = "https://chirp.example/nadia/2";
    embed["id"] = json!(embed_id().to_string());
    embed["url"] = json!(url);
    let mut rt = conversation("");
    rt.update(move |shell, _tx| {
        let id = message_id(3);
        let message: Message = serde_json::from_value(json!({
            "id": id.to_string(),
            "channel_id": shell.tabs.shown().unwrap().key.channel.to_string(),
            "author_id": papo_sdk::Uuid::from_u128(0x4002).to_string(),
            "content": url,
            "created_at": "2026-11-20T12:03:00Z",
            "embeds": [embed],
        }))
        .unwrap();
        shell.tabs.shown_mut().unwrap().items.set(
            2,
            Arc::new(TimelineItem::Message {
                id,
                message: Arc::new(message),
                content: Arc::new(MessageContent::parse(url)),
                reply: None,
                pending: None,
            }),
        );
    });
    settle(&mut rt);
    rt
}

/// A post by Nadia Okafor with `text`.
fn post(text: &str) -> Runtime<Shell> {
    with_embed(json!({
        "kind": "post",
        "provider": "Chirp",
        "description": text,
        "details": {
            "author_name": "Nadia Okafor",
            "author_handle": "@nadia_builds",
            "published_at": "2026-11-20T12:01:00Z",
        },
    }))
}

/// The card's Read more's key.
fn more_key() -> String {
    format!("media-{}-0-card-more", message_id(3))
}

fn drawn(rt: &Runtime<Shell>, key: &str) -> bool {
    rt.elements()
        .into_iter()
        .any(|element| element.key.as_deref() == Some(key))
}

fn open_preview(rt: &mut Runtime<Shell>) {
    click_with_pointer(rt, &more_key());
    settle(rt);
    assert!(
        rt.state.content.reader.is_some(),
        "Read more opens the preview"
    );
}

#[test]
fn read_more_shows_only_where_the_row_cuts_the_text() {
    let short = post("Reminder that the meetup moved to Thursday.");
    assert!(!drawn(&short, &more_key()), "nothing more to show");
    let long = post(&long_text());
    assert!(drawn(&long, &more_key()));
    let tree = long.accessibility_json().to_string();
    assert!(
        tree.contains("Read the whole post by Nadia Okafor"),
        "{tree}"
    );
}

#[test]
fn the_preview_opens_beside_its_card_whole_and_escape_gives_the_message_back() {
    let mut rt = post(&long_text());
    open_preview(&mut rt);
    let tree = rt.accessibility_json().to_string();
    assert!(tree.contains("Post by Nadia Okafor on Chirp"), "{tree}");
    assert!(tree.contains("Paragraph 14 of the post"), "the whole text");
    // Placed by `quick_preview::placement` (its own tests cover the sides); here the test
    // window's conversation is too narrow for a side, so it opens over the card, in view.
    let rect_of = |key: &str| {
        rt.elements()
            .into_iter()
            .find(|element| element.key.as_deref() == Some(key))
            .unwrap()
            .rect
    };
    let conversation = rect_of("conversation");
    let panel = rect_of("quick-preview");
    assert!(
        panel[0] >= conversation[0] && panel[0] + panel[2] <= conversation[0] + conversation[2],
        "in the conversation: {panel:?} {conversation:?}"
    );
    press(&mut rt, Key::Escape);
    settle(&mut rt);
    assert!(rt.state.content.reader.is_none());
    let focused = rt
        .elements()
        .into_iter()
        .find(|element| element.focused)
        .and_then(|element| element.key);
    assert_eq!(
        focused.as_deref(),
        Some(message_part_key(message_id(3)).as_str())
    );
}

#[test]
fn a_press_outside_the_preview_closes_it_and_close_does_too() {
    let mut rt = post(&long_text());
    open_preview(&mut rt);
    rt.pointer_down(5.0, 5.0);
    rt.pointer_up(5.0, 5.0);
    settle(&mut rt);
    assert!(rt.state.content.reader.is_none(), "a press outside");
    open_preview(&mut rt);
    click_with_pointer(&mut rt, "quick-preview-close");
    settle(&mut rt);
    assert!(rt.state.content.reader.is_none(), "Close");
}

#[test]
fn preview_leads_the_cards_menu_only_when_there_is_more() {
    let menu_items = |rt: &mut Runtime<Shell>| {
        let at = crate::message_media::received::MediaAt {
            surface: crate::message_media::received::MediaSurface::Timeline,
            account: rt.state.tabs.shown().unwrap().key.account,
            channel: rt.state.tabs.shown().unwrap().key.channel,
            message: message_id(3),
            index: 0,
        };
        rt.update(move |shell, tx| {
            shell.press_card(at, crate::link_cards::CardPress::Menu([10.0, 10.0]), tx);
        });
        settle(rt);
        let menu = rt.state.nav.menu.as_ref().expect("the card's menu");
        menu.entries
            .iter()
            .filter_map(|entry| match entry {
                crate::menu::Entry::Item(item) => Some(item.label.clone()),
                _ => None,
            })
            .collect::<Vec<_>>()
    };
    let mut short = post("Short.");
    assert_eq!(menu_items(&mut short), ["Open link", "Copy link"]);
    let mut long = post(&long_text());
    assert_eq!(menu_items(&mut long), ["Preview", "Open link", "Copy link"]);
}

#[test]
fn an_issue_leads_with_its_state_and_its_meta_row() {
    let rt = with_embed(json!({
        "kind": "pull_request",
        "provider": "Depot",
        "title": "Fix the reconnect loop after resume",
        "author": { "name": "yuki" },
        "details": {
            "repository": "lumen/relay",
            "number": 482,
            "state": "merged",
            "comments": 12,
            "labels": ["bug", "gateway"],
        },
    }));
    let tree = rt.accessibility_json().to_string();
    for words in [
        "Merged",
        "lumen/relay #482",
        "Fix the reconnect loop after resume",
        "by yuki · 12 comments",
        "gateway",
    ] {
        assert!(tree.contains(words), "{words}: {tree}");
    }
}

#[test]
fn a_repository_reads_as_owner_slash_name_with_its_meta_row_and_owner_picture() {
    let rt = with_embed(json!({
        "kind": "repository",
        "provider": "Depot",
        // The server relays the owner's avatar as the card's thumbnail.
        "thumbnail": { "mime_type": "image/png", "width": 460, "height": 460 },
        "description": "A small gateway that keeps chat sessions alive across reconnects.",
        "details": {
            "repository": "lumen/relay",
            "language": "Rust",
            "stars": 1200,
            "license": "MIT",
            "updated_at": "2026-11-17T09:00:00Z",
        },
    }));
    let tree = rt.accessibility_json().to_string();
    for words in [
        "lumen / relay",
        "Rust",
        "1200",
        "MIT",
        "Updated 17 November",
    ] {
        assert!(tree.contains(words), "{words}: {tree}");
    }
    let thumbnail = format!("media-{}-0", message_id(3));
    assert!(drawn(&rt, &thumbnail), "the owner's picture");
}

#[test]
fn a_cut_at_a_paragraphs_end_draws_those_lines_without_an_ellipsis() {
    let text = (1..=12)
        .map(|n| format!("Line {n}."))
        .collect::<Vec<_>>()
        .join("\n");
    let rt = post(&text);
    assert!(drawn(&rt, &more_key()));
    let tree = rt.accessibility_json().to_string();
    assert!(tree.contains("Line 8."), "{tree}");
    assert!(
        !tree.contains("Line 9."),
        "the row ends at its eighth line: {tree}"
    );
}

#[test]
fn an_issue_with_no_comments_leaves_the_count_out() {
    let rt = with_embed(json!({
        "kind": "pull_request",
        "provider": "GitHub",
        "title": "Android: rebuild the app around the shared SDK",
        "author": { "name": "chriexpe" },
        "details": { "repository": "chriexpe/papo-frontend", "number": 456, "state": "merged", "comments": 0 },
    }));
    let tree = rt.accessibility_json().to_string();
    assert!(tree.contains("by chriexpe"), "{tree}");
    assert!(!tree.contains("0 comments"), "{tree}");
}
