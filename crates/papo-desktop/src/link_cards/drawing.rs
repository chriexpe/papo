//! What every kind of card draws with (`papo-link-cards-design.md` §4): the card's place,
//! bounds, rule and style in one [`Drawing`], with the parts kinds share (Read more, the
//! title as the page's link, the text in its kind's lines, the picture, the footer), the
//! rule's colour, and the fields grid that Quick Preview shows whole. Pure.

use papo_sdk_ui::{LinkCard, LinkPreview, MediaBounds};
use rune::{Color, El, Link, LinkPaint, Span, col, el, rich, row, text};

use crate::design::{
    CARD_FIELD_COLUMN_GAP_PT, CARD_FIELD_ROW_GAP_PT, CARD_FIELD_VALUE_LINES, CARD_FIELDS_PER_ROW,
    Font, LINK_UNDERLINE_ALPHA, Look, TYPE_CAPTION, TYPE_CAPTION_MEDIUM, TYPE_SMALL, card_rule,
    srgb8,
};
use crate::message_media::received::{MediaAt, MediaStyle};
use crate::timeline::TimelineHost;
use crate::timeline::content::Press;

/// What a card's parts are drawn from.
pub(crate) struct Drawing<'a> {
    pub(crate) at: MediaAt,
    pub(crate) preview: &'a LinkPreview,
    pub(crate) card: &'a LinkCard,
    /// The card's picture box bounds: Embed size in the card's column, as wide as its parts.
    pub(crate) bounds: MediaBounds,
    /// The rule's colour, which a provider's letter tile shares.
    pub(crate) rule: Color,
    pub(crate) style: &'a MediaStyle,
    pub(crate) look: &'a Look,
}

impl Drawing<'_> {
    /// Read more, when the row cuts something of this card and its surface offers the preview
    /// (`more`).
    pub(super) fn read_more<S: TimelineHost>(&self) -> Option<El> {
        let offered = super::more::offers_preview(self.style)
            && super::more::has_more(self.card, self.bounds.max_width_pt, self.look);
        offered.then(|| super::more::read_more::<S>(self.at, self.card, self.look))
    }

    /// `words` as the card's title in `font`: the page's link when it has one.
    pub(super) fn title<S: TimelineHost>(&self, words: &str, font: Font) -> El {
        let ink = self.look.palette.text_primary;
        let spans = vec![Span::new(0, words.len()).color(ink)];
        title_text::<S>(
            self.at,
            self.card,
            words,
            spans,
            font,
            self.style.interactive,
            self.look,
        )
    }

    /// The card's text in its kind's font, colour and lines, not selectable (§15.1).
    pub(super) fn body(&self, color: Color) -> Option<El> {
        let value = self.card.description.as_ref()?;
        let font = super::more::body_font(self.card.kind);
        let lines = self.card.kind.body_lines();
        let width = super::more::body_width(self.card, self.bounds.max_width_pt, self.look);
        let shown = super::more::row_text(value, font, lines, width, self.look);
        Some(
            text(shown)
                .font(self.look.font(font))
                .color(color)
                .max_lines(lines as usize)
                .w_full(),
        )
    }

    /// The card's own picture, relayed clip or provider poster, in its reserved box.
    pub(super) fn picture<S: TimelineHost>(&self) -> Option<El> {
        super::view::picture::<S>(
            self.at,
            self.preview,
            self.card,
            self.bounds,
            self.style,
            self.rule,
            self.look,
        )
    }

    /// The server's footer line, `type.caption` in `text.muted`.
    pub(super) fn footer(&self, words: Option<String>) -> Option<El> {
        words.map(|words| {
            text(words)
                .font(self.look.font(TYPE_CAPTION))
                .color(self.look.palette.text_muted)
                .w_full()
        })
    }
}

/// A card's rule: an issue's state colour, else the embed's own colour, each held to 3:1 on
/// the message list, else `line.strong` (§15.1, §4.4).
pub(crate) fn rule_of(card: &LinkCard, look: &Look) -> Color {
    if let Some(state) = card.details.state {
        return crate::design::state_colours(state, &look.palette).rule;
    }
    card.colour.map_or(look.palette.line_strong, |channels| {
        card_rule(srgb8(channels), &look.palette)
    })
}

/// The title, which is the link: underlined at 40 % under the pointer or the keyboard, opened
/// by §9's link rules. Without a safe page it is plain text. `spans` colour its parts (a
/// repository's slash is muted).
pub(crate) fn title_text<S: TimelineHost>(
    at: MediaAt,
    card: &LinkCard,
    title: &str,
    spans: Vec<Span>,
    font: Font,
    interactive: bool,
    look: &Look,
) -> El {
    let ink = look.palette.text_primary;
    let words = rich(title.to_owned(), spans)
        .font(look.font(font))
        .color(ink)
        .w_full();
    // Inside a confirmation the message only shows: no link opens there.
    let Some(page) = card.page.as_ref().filter(|_| interactive) else {
        return words;
    };
    let whole = LinkPaint::new().underline(ink.alpha(LINK_UNDERLINE_ALPHA));
    let address = page.address.clone();
    let key = crate::timeline::TimelineKey {
        account: at.account,
        channel: at.channel,
    };
    let message = at.message;
    words
        .link(
            Link::new(0..title.len(), Press::Url(address.clone()).id())
                .hover(whole)
                .focused(whole)
                .help(address),
        )
        .on_link(move |host: &mut S, id: &str, tx| {
            if let Some(press) = Press::parse(id) {
                host.content_pressed(key, message, press, tx);
            }
        })
}

/// The fields, three to a row, each its label over its value: in a row cut to a line and two
/// (§15.1), in Quick Preview whole and selectable (`whole`).
pub(crate) fn fields(card: &LinkCard, whole: bool, look: &Look) -> El {
    let mut rows = col().w_full().gap(CARD_FIELD_ROW_GAP_PT);
    let value_lines = if whole {
        usize::MAX
    } else {
        CARD_FIELD_VALUE_LINES
    };
    for chunk in card.fields.chunks(CARD_FIELDS_PER_ROW) {
        let mut line = row().w_full().gap(CARD_FIELD_COLUMN_GAP_PT).items_start();
        for field in chunk {
            let label = text(field.label.clone())
                .font(look.font(TYPE_CAPTION_MEDIUM))
                .color(look.palette.text_muted);
            let label = if whole {
                label.w_full().selectable(true)
            } else {
                label.truncate()
            };
            line = line.child(
                col().grow(1.0).min_w(0.0).child(label).child(
                    text(field.value.clone())
                        .font(look.font(TYPE_SMALL))
                        .color(look.palette.text_primary)
                        .max_lines(value_lines)
                        .w_full()
                        .selectable(whole),
                ),
            );
        }
        // A short last row keeps its columns where the full rows have them.
        for _ in chunk.len()..CARD_FIELDS_PER_ROW {
            line = line.child(el().grow(1.0).min_w(0.0));
        }
        rows = rows.child(line);
    }
    rows
}
