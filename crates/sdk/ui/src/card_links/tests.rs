//! Which links give way to their cards, and how the rest are drawn, from messages as people
//! write them.

use super::*;
use crate::link_preview::preview;
use papo_sdk::{Embed, Uuid};

/// A card the server made for `source`, whose page says it is `canonical`.
fn card(n: u128, source: &str, canonical: &str) -> LinkPreview {
    preview(&Embed {
        id: Some(Uuid::from_u128(n).to_string()),
        source_type: Some("link".into()),
        fetch_method: Some("opengraph".into()),
        url: Some(canonical.into()),
        source_url: Some(source.into()),
        title: Some("A page".into()),
        ..Default::default()
    })
    .expect("a card")
}

fn drawn(text: &str, previews: &[LinkPreview], setting: CardLinkSetting) -> Option<MessageContent> {
    card_link_content(&MessageContent::parse(text), previews, setting)
}

fn texts(content: &MessageContent) -> Vec<String> {
    content
        .blocks
        .iter()
        .map(|block| match block {
            Block::Paragraph(inlines) => inlines
                .iter()
                .map(|inline| match inline {
                    Inline::Text { text, .. } => text.clone(),
                    Inline::LinkLine { text, .. } => format!("[line {text}]"),
                    Inline::LineBreak => "⏎".to_owned(),
                    other => format!("{other:?}"),
                })
                .collect(),
            Block::BlankLine => "(blank)".to_owned(),
            other => format!("{other:?}"),
        })
        .collect()
}

const LONG: &str = "https://example.com/articles/2026/a-long-story-about-links";

#[test]
fn whole_draws_every_link_as_parsed() {
    let cards = [card(1, LONG, LONG)];
    assert_eq!(drawn(LONG, &cards, CardLinkSetting::Whole), None);
}

#[test]
fn in_the_card_a_link_only_message_draws_no_text() {
    let cards = [card(1, LONG, LONG)];
    let content = drawn(LONG, &cards, CardLinkSetting::InCard).unwrap();
    assert!(content.is_empty());
}

#[test]
fn in_the_card_the_comment_stays_and_the_link_line_goes() {
    let cards = [card(1, LONG, LONG)];
    let content = drawn(
        &format!("look at this\n{LONG}"),
        &cards,
        CardLinkSetting::InCard,
    )
    .unwrap();
    assert_eq!(texts(&content), ["look at this"]);

    let content = drawn(
        &format!("{LONG}\nlook at this"),
        &cards,
        CardLinkSetting::InCard,
    )
    .unwrap();
    assert_eq!(texts(&content), ["look at this"]);
}

#[test]
fn a_link_set_apart_by_a_blank_line_takes_the_blank_line_with_it() {
    let cards = [card(1, LONG, LONG)];
    let content = drawn(
        &format!("look at this\n\n{LONG}"),
        &cards,
        CardLinkSetting::InCard,
    )
    .unwrap();
    assert_eq!(texts(&content), ["look at this"]);

    let content = drawn(
        &format!("{LONG}\n\nlook at this"),
        &cards,
        CardLinkSetting::InCard,
    )
    .unwrap();
    assert_eq!(texts(&content), ["look at this"]);
}

#[test]
fn several_links_each_alone_on_its_line_all_give_way() {
    let second = "https://example.org/b";
    let cards = [card(1, LONG, LONG), card(2, second, second)];
    let content = drawn(
        &format!("two pages\n{LONG}\n{second}"),
        &cards,
        CardLinkSetting::InCard,
    )
    .unwrap();
    assert_eq!(texts(&content), ["two pages"]);
}

#[test]
fn one_line_keeps_a_link_alone_on_its_line_as_a_line_link() {
    let cards = [card(1, LONG, LONG)];
    let content = drawn(&format!("look\n{LONG}"), &cards, CardLinkSetting::OneLine).unwrap();
    assert_eq!(texts(&content), [format!("look⏎[line {LONG}]")]);
}

#[test]
fn a_link_inside_a_sentence_is_its_host_and_24_characters() {
    let cards = [card(1, LONG, LONG)];
    for setting in [CardLinkSetting::OneLine, CardLinkSetting::InCard] {
        let content = drawn(&format!("read {LONG} today"), &cards, setting).unwrap();
        assert_eq!(
            texts(&content),
            ["read example.com/articles/2026/a-long-st… today"]
        );
    }
}

#[test]
fn a_short_link_inside_a_sentence_loses_only_its_scheme() {
    let short = "https://example.com/a";
    let cards = [card(1, short, short)];
    let content = drawn(
        &format!("read {short} today"),
        &cards,
        CardLinkSetting::InCard,
    )
    .unwrap();
    assert_eq!(texts(&content), ["read example.com/a today"]);
}

#[test]
fn a_link_set_apart_by_several_blank_lines_takes_them_all() {
    let cards = [card(1, LONG, LONG)];
    let content = drawn(
        &format!("look at this\n\n\n\n{LONG}"),
        &cards,
        CardLinkSetting::InCard,
    )
    .unwrap();
    assert_eq!(texts(&content), ["look at this"]);

    let content = drawn(
        &format!("{LONG}\n\n\n\nlook at this"),
        &cards,
        CardLinkSetting::InCard,
    )
    .unwrap();
    assert_eq!(texts(&content), ["look at this"]);
}

#[test]
fn a_link_without_a_card_is_drawn_whole() {
    let other = "https://example.org/elsewhere/with/a/long/path/indeed";
    let cards = [card(1, LONG, LONG)];
    let content = drawn(&format!("{other}\n{LONG}"), &cards, CardLinkSetting::InCard).unwrap();
    assert_eq!(texts(&content), [other]);
    assert_eq!(drawn(LONG, &[], CardLinkSetting::InCard), None);
}

#[test]
fn a_card_pairs_by_its_source_not_its_canonical_page() {
    let typed = "https://fixvx.com/someone/status/1234567890123456789";
    let cards = [card(
        1,
        typed,
        "https://x.com/someone/status/1234567890123456789",
    )];
    let content = drawn(typed, &cards, CardLinkSetting::InCard).unwrap();
    assert!(content.is_empty());

    let canonical_only = [card(2, "https://x.com/a", typed)];
    assert_eq!(drawn(typed, &canonical_only, CardLinkSetting::InCard), None);
}

#[test]
fn pairing_reads_both_addresses_as_the_server_normalizes_them() {
    // The server's key: lower-case host, no default port, no fragment, no root slash.
    let cases = [
        ("https://Example.COM/Path", "https://example.com/Path"),
        ("https://example.com:443/a", "https://example.com/a"),
        ("https://example.com/a#part", "https://example.com/a"),
        ("https://example.com", "https://example.com"),
        ("https://example.com/", "https://example.com"),
        (
            "https://example.com/a?b=1&c=2",
            "https://example.com/a?b=1&c=2",
        ),
        ("https://example.com/caf%C3%A9", "https://example.com/café"),
        ("www.example.com/a", "https://www.example.com/a"),
    ];
    for (n, (typed, key)) in (1u128..).zip(cases) {
        let cards = [card(n, key, key)];
        let content = drawn(typed, &cards, CardLinkSetting::InCard);
        assert!(
            content.is_some_and(|content| content.is_empty()),
            "{typed} should pair with {key}"
        );
    }
}

#[test]
fn a_named_link_keeps_its_words() {
    let cards = [card(1, LONG, LONG)];
    assert_eq!(
        drawn(
            &format!("[the story]({LONG})"),
            &cards,
            CardLinkSetting::InCard
        ),
        None
    );
}

#[test]
fn a_link_in_a_quote_or_a_list_is_drawn_whole() {
    let cards = [card(1, LONG, LONG)];
    assert_eq!(
        drawn(&format!("> {LONG}"), &cards, CardLinkSetting::InCard),
        None
    );
    assert_eq!(
        drawn(&format!("- {LONG}"), &cards, CardLinkSetting::InCard),
        None
    );
}

#[test]
fn a_gif_link_has_no_card_to_give_way_to() {
    let gif = preview(&Embed {
        id: Some(Uuid::from_u128(9).to_string()),
        source_type: Some("link".into()),
        fetch_method: Some("gif".into()),
        url: Some(LONG.into()),
        source_url: Some(LONG.into()),
        thumbnail: Some(papo_sdk::EmbedMedia {
            mime_type: Some("image/gif".into()),
            width: Some(10),
            height: Some(10),
            ..Default::default()
        }),
        ..Default::default()
    })
    .unwrap();
    assert_eq!(drawn(LONG, &[gif], CardLinkSetting::InCard), None);
}

#[test]
fn the_address_line_shows_the_real_host_and_the_rest() {
    let typed = "https://fixvx.com/someone/status/1";
    let LinkPreview::Card(fixed) = card(1, typed, "https://x.com/someone/status/1") else {
        panic!("a card");
    };
    let address = card_address(&fixed, CardLinkSetting::InCard).unwrap();
    assert_eq!(address.host, "fixvx.com");
    assert_eq!(address.rest, "/someone/status/1");
    assert_eq!(address.address, typed);
    assert_eq!(card_address(&fixed, CardLinkSetting::OneLine), None);
    assert_eq!(card_address(&fixed, CardLinkSetting::Whole), None);

    let LinkPreview::Card(root) = card(2, "https://example.com", "https://example.com") else {
        panic!("a card");
    };
    assert_eq!(
        card_address(&root, CardLinkSetting::InCard).unwrap().rest,
        ""
    );
}

#[test]
fn a_card_without_a_source_has_no_address_line() {
    let LinkPreview::Card(mut card) = card(1, LONG, LONG) else {
        panic!("a card");
    };
    card.source = None;
    assert_eq!(card_address(&card, CardLinkSetting::InCard), None);
}
