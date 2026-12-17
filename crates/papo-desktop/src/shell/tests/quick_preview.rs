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
    let url = embed["url"]
        .as_str()
        .unwrap_or("https://x.com/demo/status/2")
        .to_owned();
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
                content: Arc::new(MessageContent::parse(&url)),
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
        "author": {"name":"Nadia Okafor"},
        "provider": "Chirp",
        "description": text,
        "details": {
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
fn a_clipped_field_opens_in_full_with_the_source_truncation_notice() {
    let mut rt = with_embed(json!({
        "description":"Short",
        "fields":[{"name":"Author","value":"First\nSecond\nLast line"}],
        "details":{"truncated":true},
    }));
    open_preview(&mut rt);
    let tree = rt.accessibility_json().to_string();
    assert!(tree.contains("Last line"), "{tree}");
    assert!(tree.contains(crate::strings::preview_shortened()), "{tree}");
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
fn a_generated_page_image_opens_in_the_reader_without_clipping_the_text() {
    let mut rt = with_embed(json!({
        "url":"https://github.com/example/project",
        "title":"Example project",
        "description":"Short summary",
        "thumbnail":{"mime_type":"image/webp","width":1024,"height":512},
    }));
    assert!(drawn(&rt, &more_key()));
    open_preview(&mut rt);
    let tree = rt.accessibility_json().to_string();
    assert!(tree.contains("Short summary"));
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
fn a_viewer_download_recovers_the_inline_embed_after_a_failed_read() {
    use crate::media_store::MediaOf;
    let mut rt = with_embed(json!({
        "fetch_method": "opengraph",
        "thumbnail": {"mime_type": "image/webp", "width": 240, "height": 320},
        "author": {"name": "Author", "media": {"mime_type": "image/webp"}},
        "details": {"author_handle": "@author"}
    }));
    rt.update(|shell, tx| {
        let timeline = shell.tabs.shown().unwrap();
        let account = timeline.key.account;
        let message = Arc::clone(timeline.message(message_id(3)).unwrap().0);
        let (pictures, _) = shell.previews_wanted(account, &[(message, false)], &shell.look(false));
        assert!(matches!(pictures[0].key.of, MediaOf::EmbedPicture { .. }));
        assert!(matches!(pictures[1].key.of, MediaOf::EmbedAvatar { .. }));
        let jobs = shell.media.want(pictures);
        shell.media.landed(jobs[0], None, 0);
        tx.focus(crate::timeline::rows::message_key(message_id(3)), true);
    });
    settle(&mut rt);
    press(&mut rt, Key::Text("o".to_owned()));
    settle(&mut rt);
    let key = rt.state.viewer.as_ref().unwrap().item().unwrap().key;
    assert!(rt.state.media.view().get(key).unwrap().failed);
    let image = rune::ImageCache::new(Arc::new(|| {})).rgba(4, 4, vec![200; 64]);
    image.wait().unwrap();
    rt.update(move |shell, _| assert!(shell.viewer_picture_loaded(key, Some(image))));
    assert!(!rt.state.media.view().get(key).unwrap().failed);
}

#[test]
fn only_visible_copies_of_an_embed_request_a_single_video_probe() {
    let mut rt = with_embed(json!({
        "fetch_method":"opengraph",
        "video":{"mime_type":"video/mp4", "width":640, "height":360}
    }));
    rt.update(|shell, _| {
        let open = shell.tabs.shown_mut().unwrap();
        let account = open.key.account;
        let message = Arc::clone(open.message(message_id(3)).unwrap().0);
        let key = crate::media_store::MediaKey::embed_clip(account, embed_id());
        shell.videos.store = crate::video_store::VideoStore::default();
        open.rows_visible(0..2);
        shell.want_media();
        assert!(shell.videos.store.view().get(key).is_none());
        let copies = vec![(message, false); 4];
        let (_, videos) = shell.previews_wanted(account, &copies, &shell.look(false));
        assert_eq!(videos.len(), 4);
        let jobs = shell.videos.store.want(videos);
        assert_eq!(jobs.len(), 1);
        assert_eq!(jobs[0].key, key);
        assert_eq!(
            shell
                .videos
                .store
                .probed(key, Err(crate::playback::PlaybackFailure::Broken)),
            Vec::new()
        );
    });
}
