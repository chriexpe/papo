//! History can arrive in crawl completion order. Only linked embeds with
//! known positions move, leaving authored cards and unmatched URLs in place.

use papo_sdk::{Embed, Message};
use pulldown_cmark::{Event, Parser, Tag};
use std::collections::{HashMap, VecDeque};
use url::Url;

/// The message's embeds in displayed order, before filtering or limiting.
/// Unmatched URLs and custom cards keep their original positions.
#[must_use]
pub fn embeds_in_link_order(message: &Message) -> Vec<&Embed> {
    let mut embeds: Vec<_> = message.embeds.iter().flatten().collect();
    let Some(text) = message.content.as_deref().filter(|_| embeds.len() > 1) else {
        return embeds;
    };
    let mut positions = link_positions(text);
    let mut slots = Vec::new();
    let mut matched = Vec::new();
    for (index, &embed) in embeds.iter().enumerate() {
        if embed.source_type.as_deref() != Some("custom")
            && let Some(url) = embed.url.as_deref().and_then(|s| Url::parse(s.trim()).ok())
            && let Some(position) = positions.get_mut(&url).and_then(VecDeque::pop_front)
        {
            slots.push(index);
            matched.push((position, embed));
        }
    }
    matched.sort_by_key(|&(position, _)| position);
    for (index, (_, embed)) in slots.into_iter().zip(matched) {
        embeds[index] = embed;
    }
    embeds
}

/// Explicit Markdown destinations each count once, regardless of label or
/// formatting. Scan only the gaps for bare addresses so a URL in a label,
/// code sample or image cannot move a card.
fn link_positions(text: &str) -> HashMap<Url, VecDeque<usize>> {
    let mut positions = HashMap::<Url, VecDeque<usize>>::new();
    let mut record = |start: usize, address: &str| {
        if let Ok(url) = Url::parse(address) {
            positions.entry(url).or_default().push_back(start);
        }
    };
    let mut start = 0;
    if text.contains(['[', '<', '`', '~', '\t']) || text.contains("    ") {
        for (event, range) in Parser::new(text).into_offset_iter() {
            if range.start < start {
                continue;
            }
            let destination = match event {
                Event::Start(Tag::Link { dest_url, .. }) => Some(dest_url),
                Event::Start(Tag::Image { .. } | Tag::CodeBlock(_) | Tag::HtmlBlock)
                | Event::Code(_)
                | Event::Html(_)
                | Event::InlineHtml(_) => None,
                _ => continue,
            };
            for (span, address) in crate::message_content::web_addresses(&text[start..range.start])
            {
                record(start + span.start, &address);
            }
            if let Some(url) = destination {
                record(range.start, &url);
            }
            start = range.end;
        }
    }
    for (span, address) in crate::message_content::web_addresses(&text[start..]) {
        record(start + span.start, &address);
    }
    positions
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::link_preview::{LinkPreview, link_previews};
    use papo_sdk::Uuid;

    fn article(n: u128, url: &str) -> Embed {
        Embed {
            id: Some(Uuid::from_u128(n).to_string()),
            title: Some(n.to_string()),
            url: Some(url.into()),
            ..Embed::default()
        }
    }

    #[test]
    fn history_matches_whole_links_before_the_three_card_limit() {
        let message = Message {
            content: Some("[one](https://a.example/x?i=1) <https://B.example> https://a.example/x, https://c.example".into()),
            embeds: Some(vec![
                article(4, "https://c.example"),
                article(3, "https://a.example/x"),
                article(2, "https://b.example/"),
                article(1, "https://a.example/x?i=1"),
            ]),
            ..Message::default()
        };
        let ids: Vec<_> = link_previews(&message)
            .into_iter()
            .filter_map(|p| match p {
                LinkPreview::Card(card) => Some(card.embed.as_u128()),
                LinkPreview::Media(_) => None,
            })
            .collect();
        assert_eq!(ids, [1, 2, 3]);
    }

    #[test]
    fn adjacent_markdown_links_use_destinations_and_ignore_code() {
        let message = Message {
            content: Some(
                "`https://b.example` [a](https://a.example)[b](https://b.example)".into(),
            ),
            embeds: Some(vec![
                article(2, "https://b.example"),
                article(1, "https://a.example"),
            ]),
            ..Message::default()
        };
        assert_eq!(
            embeds_in_link_order(&message)[0].title.as_deref(),
            Some("1")
        );
    }

    #[test]
    fn indented_code_does_not_decide_the_first_card() {
        let message = Message {
            content: Some("    https://b.example\n\nhttps://a.example https://b.example".into()),
            embeds: Some(vec![
                article(2, "https://b.example"),
                article(1, "https://a.example"),
            ]),
            ..Message::default()
        };
        assert_eq!(
            embeds_in_link_order(&message)[0].title.as_deref(),
            Some("1")
        );
    }

    #[test]
    fn repeated_links_are_stable_and_unmatched_and_custom_cards_keep_their_slots() {
        let mut custom = article(2, "https://a.example");
        custom.source_type = Some("custom".into());
        let message = Message {
            content: Some("https://a.example https://b.example https://a.example".into()),
            embeds: Some(vec![
                article(1, "https://b.example"),
                custom,
                article(3, "https://other.example"),
                article(4, "https://a.example"),
                article(5, "https://a.example"),
            ]),
            ..Message::default()
        };
        let titles: Vec<_> = embeds_in_link_order(&message)
            .into_iter()
            .filter_map(|e| e.title.as_deref())
            .collect();
        assert_eq!(titles, ["4", "2", "3", "1", "5"]);
    }
}
