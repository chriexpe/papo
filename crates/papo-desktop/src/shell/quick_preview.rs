//! Quick Preview on the desktop (`papo-link-cards-design.md` §3.1, §3.3): a reading panel for
//! one card, beside it in the conversation.
//!
//! It opens from Read more and from Preview in a link's or a message's menu, only for a card
//! that holds more than its row shows. It is not a pill, so it opens beside the card,
//! top-aligned with it, on the side of the conversation with room, moved up to stay in view
//! and clear of the composer; with neither side 320 pt wide it opens over the card, aligned
//! with its start. It is not modal: nothing dims, the source message takes
//! `highlight.selected`, and the timeline keeps scrolling under it. Escape and Close shut it
//! and give the keyboard back to the message; a press outside shuts it too. Opening another
//! card's replaces it. An edit that drops the card, or the conversation going away, closes it.
//!
//! What it shows is `link_cards::reading`'s; its header (the provider, Copy text, Copy link,
//! Open in browser, Close) is `header`'s.

use papo_sdk::Uuid;
use papo_sdk_ui::{CardKind, LinkCard, LinkPreview, MediaBounds};
use rune::{Cx, El, Key, KeyEvent, PointerButton, PointerEvent, ScrollSpec, Tx, col, el};

use super::Shell;
use crate::design::{
    Look, PILL_OUTLINE_PT, PressedKeyboard, RADIUS_PILL, READER_ENTER_S, READER_ENTER_SCALE,
    READER_HEIGHT_SHARE, READER_INSET_PT, READER_LEAVE_S, READER_MIN_SIDE_PT, READER_PAD_PT,
    READER_WIDTH_PT, Surfaces,
};
use crate::link_cards::drawing::{Drawing, rule_of};
use crate::link_cards::reading::{self, READER_TEXT_KEY, reader_at};
use crate::link_cards::view::card_key;
use crate::message_media::received::MediaAt;
use crate::strings;
use crate::timeline::rows::message_part_key;

mod header;

/// The panel's element key.
pub(super) const READER_KEY: &str = "quick-preview";

/// The open preview.
pub(crate) struct Reader {
    /// The card's place in the timeline: its message and its media place.
    pub(super) at: MediaAt,
    /// The card's embed: an edit that moves another card into its place closes the preview.
    pub(super) embed: Uuid,
    /// Which copy shows its check, and until when (clock seconds).
    copied: Option<(header::Copied, f64)>,
}

impl Shell {
    /// Opens the preview of the card at `at` (the timeline's), when it has more than its row
    /// shows; it replaces one already open.
    pub(super) fn open_reader(&mut self, at: MediaAt, tx: &mut Tx) {
        let Some(LinkPreview::Card(card)) = self.preview_at(at) else {
            return;
        };
        if !self.card_has_more(&card) {
            return;
        }
        self.content.reader = Some(Reader {
            at,
            embed: card.embed,
            copied: None,
        });
        self.want_media();
        // The panel takes the keyboard without a ring: its edge is the pill's outline, and
        // its buttons ring as Tab reaches them.
        tx.focus(READER_KEY, false);
    }

    /// Whether `card`, as the shown timeline draws it now, holds more than its row shows:
    /// the row's Read more and the menus' Preview ask the same.
    pub(super) fn card_has_more(&self, card: &LinkCard) -> bool {
        // Sizes are the same in every theme.
        let look = self.look(false);
        // The row's own gap beside the rule, as `timeline::row_media` draws it.
        let lead_gap_pt = crate::link_cards::rule_gap_pt(&look, self.message_layout().density);
        let bounds = crate::link_cards::picture_bounds(
            card,
            self.embed_bounds(&look).for_card(card),
            lead_gap_pt,
        );
        crate::link_cards::more::has_more(card, bounds, &look)
    }

    /// Escape or Close: the preview shuts and the keyboard goes back to its message.
    fn dismiss_reader(&mut self, tx: &mut Tx) {
        if let Some(reader) = self.content.reader.take() {
            self.want_media();
            tx.focus(message_part_key(reader.at.message), true);
        }
    }

    /// The open preview's card, while its message still holds it at its place.
    pub(super) fn reader_card(&self, reader: &Reader) -> Option<LinkPreview> {
        let preview = self.preview_at(reader.at)?;
        match &preview {
            LinkPreview::Card(card) if card.embed == reader.embed => Some(preview),
            _ => None,
        }
    }

    /// Closes a preview whose card is gone (an edit, a deletion, Show link previews off, the
    /// conversation closed) and ends a copy's check whose moment is over. Returns whether the
    /// view changed.
    pub(super) fn poll_reader(&mut self, clock_s: f64) -> bool {
        let Some(reader) = &self.content.reader else {
            return false;
        };
        if self.reader_card(reader).is_none() {
            self.content.reader = None;
            self.want_media();
            return true;
        }
        header::end_copied(self, clock_s)
    }

    /// The open preview, over the conversation beside its card.
    pub(super) fn quick_preview(&self, look: &Look, cx: &Cx<Shell>) -> Option<El> {
        let reader = self.content.reader.as_ref()?;
        let preview = self.reader_card(reader)?;
        let LinkPreview::Card(card) = &preview else {
            return None;
        };
        let conversation = cx.window_layout("conversation")?;
        // A card scrolled out of layout keeps its preview, at the conversation's top.
        let source = cx.window_layout(&card_key(reader.at)).unwrap_or([
            conversation[0] + READER_INSET_PT,
            conversation[1],
            0.0,
            0.0,
        ]);
        let composer_top = cx
            .window_layout(crate::composer::COMPOSER_PILL_KEY)
            .map(|rect| rect[1]);
        let drawn_height = cx.layout_size(READER_KEY).map(|[_, height]| height);
        let place = placement(conversation, source, composer_top, drawn_height);
        let style = self.media_style(look, cx.system_reduced_motion());
        let bounds = MediaBounds {
            max_width_pt: (place.width_pt - 2.0 * READER_PAD_PT.1).max(1.0),
            max_height_pt: place.max_height_pt,
        };
        let drawing = Drawing {
            at: reader_at(reader.at),
            tile: None,
            preview: &preview,
            card,
            bounds,
            rule: rule_of(card, look),
            style: &style,
            look,
        };
        let body = reading::body::<Shell>(&drawing, reader.at);
        let motion = if cx.system_reduced_motion() {
            rune::Transition::none()
        } else {
            rune::Transition::scale(READER_ENTER_SCALE).combined(rune::Transition::opacity())
        };
        Some(
            col()
                .key(READER_KEY)
                .w(place.width_pt)
                .max_h(place.max_height_pt)
                .pin(Some(place.x_pt), Some(place.y_pt), None, None)
                .radius(look.radius(RADIUS_PILL))
                .pill_surface(look)
                // It grows from the card's side (§3.3).
                .origin(if place.on_left { 1.0 } else { 0.0 }, 0.0)
                .transition(motion)
                .transition_motion(
                    rune::Curve::tween(READER_ENTER_S, rune::Easing::EASE_OUT),
                    rune::Curve::tween(READER_LEAVE_S, rune::Easing::EASE_IN),
                )
                .role("dialog")
                .label(spoken(card, &preview))
                .floating::<Shell>(PressedKeyboard::TakenBySurface)
                .no_focus_ring()
                // Observers run before the press itself, so a Read more pressed outside
                // replaces this preview rather than being closed by it.
                .on_any_press(
                    |shell: &mut Shell, _: PointerButton, press: PointerEvent, _| {
                        let inside =
                            (0.0..press.w).contains(&press.x) && (0.0..press.h).contains(&press.y);
                        if !inside {
                            shell.content.reader = None;
                            shell.want_media();
                        }
                    },
                )
                .on_key(|shell: &mut Shell, event: &KeyEvent, tx| {
                    if event.key == Key::Escape {
                        shell.dismiss_reader(tx);
                        return true;
                    }
                    if event.is_command('a') && !event.mods.shift && !event.mods.alt {
                        tx.select_all_text(READER_TEXT_KEY);
                        return true;
                    }
                    false
                })
                .child(header::header(&drawing, reader))
                .child(
                    el().h(PILL_OUTLINE_PT)
                        .w_full()
                        .fill(look.palette.line_subtle)
                        .a11y_hidden(),
                )
                .child(
                    col()
                        .key(format!("{READER_KEY}-body-{}", card.embed))
                        .w_full()
                        .min_h(0.0)
                        .shrink()
                        .scroll(ScrollSpec {
                            stick_bottom: false,
                        })
                        .child(body),
                ),
        )
    }
}

/// The preview, spoken as a dialog: "Post by {author} on {provider}", else "{title},
/// {provider}" (§3.5).
fn spoken(card: &LinkCard, preview: &LinkPreview) -> String {
    let provider = crate::link_cards::provider_of(preview);
    let author = card
        .details
        .author_name
        .as_deref()
        .or(card.details.author_handle.as_deref());
    match (card.kind, author, card.title.as_deref()) {
        (CardKind::Post, Some(author), _) => strings::preview_post_label(author, &provider),
        (_, _, Some(title)) => strings::preview_title_label(title, &provider),
        _ => strings::embed_card_label_untitled(&provider),
    }
}

/// Where the panel sits, in window points.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Placement {
    x_pt: f32,
    y_pt: f32,
    width_pt: f32,
    max_height_pt: f32,
    /// Whether it opened on the card's left, so it grows from its right edge.
    on_left: bool,
}

/// The panel's place for a card at `source` in a conversation at `conversation` (window
/// rects: x, y, width, height), above the composer's top when there is one: beside the card
/// on the side with room (the end first), top-aligned with it and moved up to stay clear of
/// the composer, else over the card, aligned with its start. Its height is at most 70 % of the
/// conversation's and what fits above the composer; `drawn_height` is its height as last laid
/// out (none before its first layout, when it counts as its tallest).
fn placement(
    conversation: [f32; 4],
    source: [f32; 4],
    composer_top: Option<f32>,
    drawn_height: Option<f32>,
) -> Placement {
    let [left_pt, top_pt, width_pt, height_pt] = conversation;
    let [card_x, card_y, card_w, _] = source;
    let right_pt = left_pt + width_pt;
    let bottom_pt = composer_top.map_or(top_pt + height_pt, |top| top.min(top_pt + height_pt));
    let max_height_pt = (height_pt * READER_HEIGHT_SHARE)
        .min(bottom_pt - top_pt - 2.0 * READER_INSET_PT)
        .max(1.0);
    let room_after = right_pt - (card_x + card_w) - 2.0 * READER_INSET_PT;
    let room_before = card_x - left_pt - 2.0 * READER_INSET_PT;
    let (x_pt, panel_w, on_left) = if room_after >= READER_MIN_SIDE_PT {
        let panel_w = room_after.min(READER_WIDTH_PT);
        (card_x + card_w + READER_INSET_PT, panel_w, false)
    } else if room_before >= READER_MIN_SIDE_PT {
        let panel_w = room_before.min(READER_WIDTH_PT);
        (card_x - READER_INSET_PT - panel_w, panel_w, true)
    } else {
        let panel_w = (width_pt - 2.0 * READER_INSET_PT).clamp(1.0, READER_WIDTH_PT);
        let x_pt = card_x
            .min(right_pt - READER_INSET_PT - panel_w)
            .max(left_pt + READER_INSET_PT);
        (x_pt, panel_w, false)
    };
    // Top-aligned with the card, moved up so it stays above the composer and down so it
    // stays in the conversation.
    let height_pt = drawn_height.map_or(max_height_pt, |drawn| drawn.min(max_height_pt));
    let y_pt = card_y
        .min(bottom_pt - READER_INSET_PT - height_pt)
        .max(top_pt + READER_INSET_PT);
    Placement {
        x_pt,
        y_pt,
        width_pt: panel_w,
        max_height_pt,
        on_left,
    }
}

#[cfg(test)]
mod tests {
    //! The panel opens on the side with room, else over its card, and never under the composer.

    use super::placement;

    const CONVERSATION: [f32; 4] = [300.0, 50.0, 900.0, 700.0];

    #[test]
    fn it_opens_after_the_card_when_that_side_has_room() {
        let place = placement(
            CONVERSATION,
            [360.0, 200.0, 400.0, 120.0],
            Some(700.0),
            Some(300.0),
        );
        assert_eq!(
            (place.x_pt, place.width_pt, place.on_left),
            (772.0, 416.0, false)
        );
        assert_eq!(place.y_pt, 200.0);
    }

    #[test]
    fn it_opens_before_the_card_when_only_that_side_has_room() {
        let place = placement(CONVERSATION, [760.0, 200.0, 400.0, 120.0], None, None);
        assert!(place.on_left);
        assert_eq!(place.x_pt + place.width_pt + 12.0, 760.0);
    }

    #[test]
    fn without_room_on_either_side_it_opens_over_the_card_at_its_start() {
        let narrow = [300.0, 50.0, 500.0, 700.0];
        let place = placement(narrow, [360.0, 200.0, 400.0, 120.0], None, None);
        assert_eq!((place.x_pt, place.on_left), (348.0, false));
        assert!(place.x_pt + place.width_pt <= 800.0 - 12.0);
    }

    #[test]
    fn a_card_near_the_composer_moves_the_panel_up_to_stay_clear_of_it() {
        let place = placement(CONVERSATION, [360.0, 640.0, 400.0, 60.0], Some(700.0), None);
        assert!(place.y_pt + place.max_height_pt <= 700.0 - 12.0);
        assert!(place.y_pt >= 50.0 + 12.0);
    }
}
