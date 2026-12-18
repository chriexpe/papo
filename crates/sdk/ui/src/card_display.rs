//! Display-only changes for links with a visible card. The parsed message and the page
//! used for navigation stay intact. Clients measure text and choose their tile width.

use papo_sdk::Message;
use url::{Position, Url};

use crate::message_content::{Block, Inline, MessageContent};
use crate::{
    CardVideo, LinkCard, LinkPreview, MediaBounds, MediaBox, MediaSize, link_previews, media_box,
};

/// How a device draws a link for which a card was actually rendered.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum LinkDisplay {
    /// Leave all message text alone.
    Whole,
    /// Ellipsize standalone links at the available width.
    OneLine,
    /// Replace standalone links with their cards and show the destination on each card.
    #[default]
    InCard,
}

/// A page without its scheme or credentials. Only the suffix may be ellipsized.
#[derive(Debug, PartialEq, Eq)]
pub struct CardAddress {
    /// The actual URL host, independent of provider attribution.
    pub host: String,
    /// Optional port, path, query and fragment.
    pub rest: String,
}

impl CardAddress {
    fn from_url(url: &Url) -> Self {
        Self {
            host: url[Position::BeforeHost..Position::AfterHost].to_owned(),
            rest: url[Position::AfterHost..].to_owned(),
        }
    }

    fn compact(&self) -> String {
        let mut suffix = self.rest.chars();
        let mut label = self.host.clone();
        label.extend(suffix.by_ref().take(24));
        if suffix.next().is_some() {
            label.push('…');
        }
        label
    }
}

/// Display tree only. Copy, editing, search and notifications use the original tree.
pub struct CardText {
    /// Displayed blocks, with isolated one-line links in their own paragraphs.
    pub content: MessageContent,
    /// Top-level block indices to ellipsize at the client's measured width.
    pub single_lines: Vec<usize>,
}

impl LinkDisplay {
    /// The destination line of a card, when the page is known and the device wants it.
    #[must_use]
    pub fn address(self, card: &LinkCard) -> Option<CardAddress> {
        if self != Self::InCard {
            return None;
        }
        let page = card.page.as_ref()?;
        Some(CardAddress::from_url(&Url::parse(&page.address).ok()?))
    }

    /// Returns a projection only for messages with visible cards. Pass Whole when cards
    /// are disabled. Bare media (including GIFs) never qualify.
    #[must_use]
    pub fn text(self, message: &Message, original: &MessageContent) -> Option<CardText> {
        if self == Self::Whole || message.embeds.as_ref().is_none_or(Vec::is_empty) {
            return None;
        }
        let pages: Vec<_> = link_previews(message)
            .into_iter()
            .filter_map(|preview| match preview {
                LinkPreview::Card(card) => card.page.map(|page| page.address),
                LinkPreview::Media(_) => None,
            })
            .collect();
        if pages.is_empty() {
            return None;
        }
        let mut output = CardText {
            content: MessageContent::default(),
            single_lines: Vec::new(),
        };
        for block in &original.blocks {
            if let Block::Paragraph(inlines) = block {
                output.paragraph(inlines, &pages, self);
            } else {
                output.content.blocks.push(block.clone());
            }
        }
        Some(output)
    }
}

impl CardText {
    fn paragraph(&mut self, inlines: &[Inline], pages: &[String], display: LinkDisplay) {
        let mut paragraph = Vec::new();
        for line in inlines.split(|part| matches!(part, Inline::LineBreak)) {
            let mut words = line.iter().filter(|part| {
                !matches!(part,
                Inline::Text { text, link: None, .. } if text.trim().is_empty())
            });
            if let Some(only) = words.next()
                && words.next().is_none()
                && matching_address(only, pages).is_some()
            {
                if display == LinkDisplay::OneLine {
                    self.flush(&mut paragraph);
                    self.single_lines.push(self.content.blocks.len());
                    self.content
                        .blocks
                        .push(Block::Paragraph(vec![only.clone()]));
                }
                continue;
            }
            if !paragraph.is_empty() {
                paragraph.push(Inline::LineBreak);
            }
            for part in line {
                let mut shown = part.clone();
                if let Inline::Text { text, .. } = &mut shown
                    && let Some(address) = matching_address(part, pages)
                {
                    *text = address.compact();
                }
                paragraph.push(shown);
            }
        }
        self.flush(&mut paragraph);
    }

    fn flush(&mut self, paragraph: &mut Vec<Inline>) {
        if !paragraph.is_empty() {
            self.content
                .blocks
                .push(Block::Paragraph(std::mem::take(paragraph)));
        }
    }
}

/// Preserve authored Markdown labels, even when their destination has a card.
fn matching_address(part: &Inline, pages: &[String]) -> Option<CardAddress> {
    let Inline::Text {
        text,
        link: Some(target),
        ..
    } = part
    else {
        return None;
    };
    if text != target && target.strip_prefix("https://") != Some(text) {
        return None;
    }
    let url = Url::parse(target).ok()?;
    if !url.username().is_empty() || url.password().is_some() {
        return None;
    }
    pages
        .iter()
        .any(|page| page == url.as_str())
        .then(|| CardAddress::from_url(&url))
}

/// The reserved box of a single portrait picture, clip or provider player.
/// Pictures and clips crop beyond 9:16. A player needs its whole viewport for controls.
/// Supply the platform tile width and available height as the bounds.
#[must_use]
pub fn portrait_tile(card: &LinkCard, bounds: MediaBounds) -> Option<MediaBox> {
    // A quote needs the normal post order. Extracting a tile would move the
    // post's own media above its author when the card stacks. Older servers
    // carry the quote in the post's fields instead.
    if card.details.quote.is_some()
        || (card.kind == crate::CardKind::Post && !card.fields.is_empty())
    {
        return None;
    }
    card.portrait_size().map(|size| media_box(size, bounds))
}

impl LinkCard {
    /// The visible portion of a portrait, before any device limits are applied.
    /// The client decides whether an embedded clip can play inline.
    #[must_use]
    pub fn portrait_size(&self) -> Option<MediaSize> {
        if self.track.is_some() || self.pictures.len() > 1 || self.details.media_from_quote {
            return None;
        }
        let size = match &self.video {
            Some(CardVideo::Provider(player)) => player.as_ref()?.size,
            Some(CardVideo::Clip { size, .. }) => *size,
            None => self.pictures.first().or(self.picture.as_ref())?.size,
        };
        let (width_px, height_px) = match size {
            MediaSize::Exact {
                width_px,
                height_px,
            }
            | MediaSize::Shape {
                width_px,
                height_px,
            } => (width_px, height_px),
            MediaSize::Unknown => return None,
        };
        if width_px == 0 || u64::from(width_px) * 4 > u64::from(height_px) * 3 {
            return None;
        }
        if matches!(self.video, Some(CardVideo::Provider(_)))
            || u64::from(width_px) * 16 >= u64::from(height_px) * 9
        {
            return Some(size);
        }
        // A crop of an exact image must still respect its native width.
        Some(match size {
            MediaSize::Exact { .. } => MediaSize::Exact {
                width_px,
                height_px: u32::try_from((u64::from(width_px) * 16 + 4) / 9).ok()?,
            },
            MediaSize::Shape { .. } => MediaSize::Shape {
                width_px: 9,
                height_px: 16,
            },
            MediaSize::Unknown => return None,
        })
    }
}

#[cfg(test)]
mod tests;
