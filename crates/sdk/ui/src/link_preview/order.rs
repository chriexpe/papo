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
    let embeds = message.embeds.as_deref().unwrap_or_default();
    if embeds.len() < 2 {
        return embeds.iter().collect();
    }
    matched_embeds(message)
        .into_iter()
        .map(|(embed, _)| embed)
        .collect()
}

/// Pair each embed with the exact occurrence that determines its position.
/// This keeps distinct fragments on repeated links and skips URLs in code.
pub(super) fn matched_embeds(message: &Message) -> Vec<(&Embed, Option<String>)> {
    let mut embeds: Vec<_> = message.embeds.iter().flatten().map(|e| (e, None)).collect();
    let Some(text) = message.content.as_deref() else {
        return embeds;
    };
    if embeds.is_empty()
        || matches!(embeds.as_slice(), [(embed, _)] if embed.source_url.is_none() && !text.contains('#'))
    {
        return embeds;
    }
    let mut positions = link_positions(text);
    let mut slots = Vec::new();
    let mut matched = Vec::new();
    for (index, &(embed, _)) in embeds.iter().enumerate() {
        if embed.source_type.as_deref() != Some("custom")
            && let Some(url) = embed
                .source_url
                .as_deref()
                .and_then(link_key)
                .or_else(|| embed.url.as_deref().and_then(link_key))
            && let Some((position, address)) = positions.get_mut(&url).and_then(VecDeque::pop_front)
        {
            slots.push(index);
            matched.push((position, embed, address));
        }
    }
    matched.sort_by_key(|&(position, _, _)| position);
    for (index, (_, embed, address)) in slots.into_iter().zip(matched) {
        embeds[index] = (embed, Some(address));
    }
    embeds
}

// The server omits fragments when it records the source URL.
fn link_key(address: &str) -> Option<Url> {
    let mut url = Url::parse(address.trim()).ok()?;
    if !matches!(url.scheme(), "http" | "https")
        || !url.username().is_empty()
        || url.password().is_some()
    {
        return None;
    }
    url.set_fragment(None);
    Some(url)
}

/// Explicit Markdown destinations each count once, regardless of label or
/// formatting. Scan only the gaps for bare addresses so a URL in a label,
/// code sample or image cannot move a card.
fn link_positions(text: &str) -> HashMap<Url, VecDeque<(usize, String)>> {
    let mut positions = HashMap::<Url, VecDeque<_>>::new();
    let mut record = |start: usize, address: String| {
        if let Some(url) = link_key(&address) {
            positions
                .entry(url)
                .or_default()
                .push_back((start, address));
        }
    };
    let mut start = 0;
    if text.contains(['[', '<', '`', '~', '\t']) || text.contains("    ") {
        let parser = Parser::new(text);
        // A reference's destination counts at its label, never its definition.
        let mut spans: Vec<_> = parser
            .reference_definitions()
            .iter()
            .map(|(_, definition)| (definition.span.clone(), None))
            .collect();
        spans.extend(parser.into_offset_iter().filter_map(|(event, range)| {
            let destination = match event {
                Event::Start(Tag::Link { dest_url, .. }) => Some(dest_url),
                Event::Start(Tag::Image { .. } | Tag::CodeBlock(_) | Tag::HtmlBlock)
                | Event::Code(_)
                | Event::Html(_)
                | Event::InlineHtml(_) => None,
                _ => return None,
            };
            Some((range, destination))
        }));
        spans.sort_by_key(|(range, _)| range.start);
        for (range, destination) in spans {
            if range.start < start {
                continue;
            }
            for (span, address) in crate::message_content::web_addresses(&text[start..range.start])
            {
                record(start + span.start, address);
            }
            if let Some(url) = destination {
                record(range.start, url.into_string());
            }
            start = range.end;
        }
    }
    for (span, address) in crate::message_content::web_addresses(&text[start..]) {
        record(start + span.start, address);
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
    fn redirected_cards_use_the_matched_occurrence_for_order_and_navigation() {
        let redirected = |id| {
            let mut post = article(id, "https://publisher.example/a");
            post.source_type = Some("link".into());
            post.source_url = Some("https://proxy.example/1".into());
            post
        };
        let message = Message {
            content: Some("`https://proxy.example/1#ignored` [one](https://proxy.example/1#first) https://b.example/ https://proxy.example/1#second".into()),
            embeds: Some(vec![article(2, "https://b.example/"), redirected(1), redirected(3)]),
            ..Message::default()
        };
        let cards = link_previews(&message);
        let addresses: Vec<_> = cards
            .iter()
            .map(|card| card.page().unwrap().address.as_str())
            .collect();
        assert_eq!(
            addresses,
            [
                "https://proxy.example/1#first",
                "https://b.example/",
                "https://proxy.example/1#second"
            ]
        );
    }

    #[test]
    fn older_servers_can_still_match_fragments_on_canonical_links() {
        let mut post = article(1, "https://a.example/page");
        post.source_type = Some("link".into());
        let address = "https://a.example/page#first";
        for (text, embeds) in [
            (address.to_owned(), vec![post.clone()]),
            (
                format!("{address}\nhttps://b.example/"),
                vec![article(2, "https://b.example/"), post],
            ),
        ] {
            let message = Message {
                content: Some(text),
                embeds: Some(embeds),
                ..Message::default()
            };
            assert_eq!(link_previews(&message)[0].page().unwrap().address, address);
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
    fn reference_destinations_count_at_the_label() {
        let message = Message {
            content: Some("[ref]: https://b.example\n\nhttps://a.example [b][ref]".into()),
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
