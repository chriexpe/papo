//! How a link that has a card is drawn (`docs/papo-link-cards-design.md` §2.1, the setting
//! "Links that have a card"): whole, on one line, or given way to its card, which then ends
//! with its address. Owns the pairing of a link in the text with its card, the drawn content
//! and the address line's parts; the setting's storage, measuring a line and the words are the
//! client's.
//!
//! A link pairs with a card when its address is the card's source, the message link the
//! server made the card for ([`LinkCard::source`]): both parsed, without their fragment. Only
//! an address written as itself pairs (`https://…` or `www.…`); a named link (`[text](url)`)
//! keeps its words. Only the message's own paragraphs change: a link in a quote, a list, a
//! table, a heading or a spoiler is drawn whole.
//!
//! The drawn content is a copy. The parsed content stays as it was for Copy text, Copy as
//! Markdown, Edit, search and notifications, which all still see the link.

use crate::link_preview::{LinkCard, LinkPreview};
use crate::message_content::{Block, Inline, MessageContent};

/// How many characters of a link inside a sentence follow its host before the ellipsis.
const SHORT_LINK_CHARS: usize = 24;

/// What ends a cut link.
const ELLIPSIS: char = '…';

/// The setting "Links that have a card". Per device, like Embed size.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum CardLinkSetting {
    /// Drawn whole, as before the setting.
    Whole,
    /// A link alone on its line takes that one line, cut at its end; one inside a sentence is
    /// its host and 24 characters of what follows (`SHORT_LINK_CHARS`).
    OneLine,
    /// A link alone on its line gives way to its card; one inside a sentence is cut as with
    /// [`CardLinkSetting::OneLine`]. Every card ends with its address. The default
    /// (Christian, 2026-12-17).
    #[default]
    InCard,
}

/// The address line that ends a card with [`CardLinkSetting::InCard`]: the source's host,
/// never cut, and the rest, cut at its end by the client.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CardAddress {
    /// The host, as the link has it.
    pub host: String,
    /// The path and query after the host; empty for a site's root.
    pub rest: String,
    /// The whole address, which a press opens.
    pub address: String,
}

/// The address line `card` ends with under `setting`: only with
/// [`CardLinkSetting::InCard`], and only for a card that knows its source link.
#[must_use]
pub fn card_address(card: &LinkCard, setting: CardLinkSetting) -> Option<CardAddress> {
    if setting != CardLinkSetting::InCard {
        return None;
    }
    let source = card.source.as_ref()?;
    let without_scheme = strip_scheme(&source.address);
    let rest = without_scheme
        .find(['/', '?'])
        .map_or("", |at| &without_scheme[at..]);
    Some(CardAddress {
        host: source.host.clone(),
        rest: if rest == "/" { "" } else { rest }.to_owned(),
        address: source.address.clone(),
    })
}

/// The content to draw for a message whose parsed content is `content` and whose drawn
/// previews are `previews` (none when Show link previews is off), under `setting`; `None` when
/// it draws as parsed.
#[must_use]
pub fn card_link_content(
    content: &MessageContent,
    previews: &[LinkPreview],
    setting: CardLinkSetting,
) -> Option<MessageContent> {
    if setting == CardLinkSetting::Whole {
        return None;
    }
    let sources: Vec<url::Url> = previews
        .iter()
        .filter_map(|preview| match preview {
            LinkPreview::Card(card) => card.source.as_ref(),
            LinkPreview::Media(_) => None,
        })
        .filter_map(|source| comparable(&source.address))
        .collect();
    if sources.is_empty() {
        return None;
    }
    let carded = |link: &str| comparable(link).is_some_and(|link| sources.contains(&link));
    let mut changed = false;
    let mut blocks: Vec<Block> = Vec::with_capacity(content.blocks.len());
    let mut dropped_blank_after = false;
    for block in &content.blocks {
        let Block::Paragraph(inlines) = block else {
            if dropped_blank_after && *block == Block::BlankLine {
                // A paragraph that gave way at the start takes the blank lines after it.
                continue;
            }
            dropped_blank_after = false;
            blocks.push(block.clone());
            continue;
        };
        dropped_blank_after = false;
        let Some(drawn) = paragraph(inlines, setting, &carded) else {
            blocks.push(block.clone());
            continue;
        };
        changed = true;
        if drawn.is_empty() {
            // The paragraph gave way whole: so do the blank lines that set it apart.
            while blocks.last() == Some(&Block::BlankLine) {
                blocks.pop();
            }
            dropped_blank_after = blocks.is_empty();
            continue;
        }
        blocks.push(Block::Paragraph(drawn));
    }
    changed.then_some(MessageContent { blocks })
}

/// One paragraph's inlines as drawn, or `None` when none of its links has a card.
fn paragraph(
    inlines: &[Inline],
    setting: CardLinkSetting,
    carded: &impl Fn(&str) -> bool,
) -> Option<Vec<Inline>> {
    let mut changed = false;
    let mut lines: Vec<Vec<Inline>> = Vec::new();
    for line in inlines.split(|inline| *inline == Inline::LineBreak) {
        match alone_on_line(line, carded) {
            Some(_) if setting == CardLinkSetting::InCard => {
                changed = true;
            }
            Some(link_line) => {
                changed = true;
                lines.push(vec![link_line]);
            }
            None => {
                let drawn: Vec<Inline> = line
                    .iter()
                    .map(|inline| match inline {
                        Inline::Text {
                            text,
                            style,
                            link: Some(link),
                            allow_tokens,
                        } if is_address(text, link) && carded(link) => {
                            let short = short_link(text);
                            changed |= short != *text;
                            Inline::Text {
                                text: short,
                                style: *style,
                                link: Some(link.clone()),
                                allow_tokens: *allow_tokens,
                            }
                        }
                        other => other.clone(),
                    })
                    .collect();
                lines.push(drawn);
            }
        }
    }
    if !changed {
        return None;
    }
    let mut drawn = Vec::new();
    for (n, line) in lines.into_iter().enumerate() {
        if n > 0 {
            drawn.push(Inline::LineBreak);
        }
        drawn.extend(line);
    }
    Some(drawn)
}

/// The line's one link that has a card, as [`Inline::LinkLine`], when the line holds nothing
/// else but spaces.
fn alone_on_line(inlines: &[Inline], carded: &impl Fn(&str) -> bool) -> Option<Inline> {
    let mut found = None;
    for inline in inlines {
        match inline {
            Inline::Text {
                text,
                style,
                link: Some(link),
                ..
            } if found.is_none() && is_address(text, link) && carded(link) => {
                found = Some(Inline::LinkLine {
                    text: text.trim().to_owned(),
                    style: *style,
                    link: link.clone(),
                });
            }
            Inline::Text {
                text, link: None, ..
            } if text.trim().is_empty() => {}
            _ => return None,
        }
    }
    found
}

/// Whether a link's words are its own address (`https://…`, or `www.…` for `https://www.…`).
fn is_address(text: &str, link: &str) -> bool {
    let text = text.trim();
    let written = if text
        .get(..4)
        .is_some_and(|start| start.eq_ignore_ascii_case("www."))
    {
        format!("https://{text}")
    } else {
        text.to_owned()
    };
    comparable(&written).is_some_and(|written| comparable(link) == Some(written))
}

/// A link inside a sentence, without its scheme: its host and [`SHORT_LINK_CHARS`]
/// characters of what follows, then an ellipsis; the whole of it when that is all.
fn short_link(text: &str) -> String {
    let address = strip_scheme(text.trim());
    let host_end = address.find(['/', '?', '#']).unwrap_or(address.len());
    let (host, rest) = address.split_at(host_end);
    if rest.chars().count() <= SHORT_LINK_CHARS {
        return address.to_owned();
    }
    let kept: String = rest.chars().take(SHORT_LINK_CHARS).collect();
    format!("{host}{kept}{ELLIPSIS}")
}

fn strip_scheme(address: &str) -> &str {
    ["https://", "http://"]
        .iter()
        .find_map(|scheme| {
            address
                .get(..scheme.len())
                .filter(|start| start.eq_ignore_ascii_case(scheme))
                .map(|_| &address[scheme.len()..])
        })
        .unwrap_or(address)
}

/// `address` as the server's cache key compares it: parsed (lower-case scheme and host, no
/// default port, a root path), without its fragment. `None` unless `http` or `https`.
fn comparable(address: &str) -> Option<url::Url> {
    let mut url = url::Url::parse(address.trim()).ok()?;
    if !matches!(url.scheme(), "http" | "https") {
        return None;
    }
    url.set_fragment(None);
    Some(url)
}

#[cfg(test)]
mod tests;
