//! The reading controls floating over the timeline's bottom right
//! (`docs/design.md` §6, Reading controls): ⌛ over ↓, ↓'s arrivals badge,
//! and the pill at the timeline's foot while ⌛ pages toward the skipped
//! block, with Cancel; the places they show in, which stay while they come
//! and go.
//!
//! Pure: what shows and what a press means are `reading`'s; the presses go
//! to the host.

use rune::{El, LoopSpec, Transition, col, icon, row, text};

use super::reading::Jump;
use super::view::{Style, TimelineHost};
use super::{OpenTimeline, TimelineKey};
use crate::badges::{Count, count_pill};
use crate::design::{
    FOCUS_RING_PT, HEADER_PILL_HEIGHT, JUMP_BUTTON_PT, JUMP_GAP, JUMP_ICON_PT, JUMP_INSET, Look,
    MENTION_PILL_OVERHANG_PT, MENTION_PILL_RING_PT, RADIUS_CONTROL, RADIUS_PILL, SPACE_LG,
    SPINNER_PERIOD_S, SPINNER_PT, Surfaces, TYPE_SMALL, TYPE_SMALL_MEDIUM,
};
use crate::icons::{ARROW_DOWN, HOURGLASS, SPINNER};
use crate::strings;

/// ⌛ over ↓ at the bottom right, each when it shows.
///
/// The stack stays, empty or not, and never fades: a fading stack would put its glass buttons
/// in a layer of their own, away from the rows behind them, where they draw solid. So the
/// buttons are what leave, each fading out with its own lens. Empty, it draws nothing and is
/// not read.
pub(super) fn jump_stack<S: TimelineHost>(open: &OpenTimeline, style: &Style) -> El {
    let place = open.place(style.hourglass);
    let reading = &open.reading;
    let has_messages = open
        .items
        .iter()
        .any(|item| matches!(item.as_ref(), papo_sdk_ui::TimelineItem::Message { .. }));
    let hourglass = reading.hourglass_shown(style.hourglass) && open.seek.is_none();
    let down = reading.down_shown(place) && has_messages;
    let key = open.key;
    let look = &style.look;
    let mut stack = col()
        .key("jump")
        .pin(
            None,
            None,
            Some(look.space(JUMP_INSET)),
            // Above the composer, which floats over the rows.
            Some(style.insets_pt[1] + look.space(JUMP_INSET)),
        )
        .gap(look.space(JUMP_GAP))
        .items_end()
        .transition(Transition::identity());
    if hourglass {
        stack = stack.child(
            round_button("hourglass", &HOURGLASS, strings::hourglass(), look)
                .on_press(move |host: &mut S| host.hourglass_pressed(key)),
        );
    }
    if down {
        let action = match reading.next_jump(place) {
            Jump::ClearBlock => strings::clear_block(),
            Jump::Message(_) => strings::first_new(),
            Jump::Latest => strings::latest(),
        };
        let arrivals = reading.arrivals();
        let label = if arrivals > 0 {
            strings::with_arrivals(action, &strings::arrivals(arrivals))
        } else {
            action.to_owned()
        };
        let mut button = round_button("down", &ARROW_DOWN, &label, look)
            .on_press(move |host: &mut S, tx: &mut rune::Tx| host.down_pressed(key, tx));
        if arrivals > 0 {
            let badge = count_pill(
                Count::exact(arrivals),
                (look.palette.accent, look.palette.accent_on),
                Some(look.palette.surface_content),
                look,
            );
            let overhang = MENTION_PILL_OVERHANG_PT + MENTION_PILL_RING_PT;
            button = button.child(
                row()
                    .key("arrivals")
                    .pin(None, Some(-overhang), Some(-overhang), None)
                    .child(badge),
            );
        }
        stack = stack.child(button);
    }
    if !hourglass && !down {
        stack = stack.a11y_hidden();
    }
    stack
}

/// The timeline's foot: ⌛'s pill's place, and the saved pill's clear of the composer floating
/// over the rows. The seek pill wins the foot while it pages.
pub(super) fn foot_places<S: TimelineHost>(open: &OpenTimeline, style: &Style) -> [El; 2] {
    let look = &style.look;
    let seeking = open
        .seek
        .is_some()
        .then(|| seeking_pill::<S>(open.key, look));
    let saved = style
        .saved_pill
        .as_deref()
        .filter(|_| seeking.is_none())
        .map(|name| saved_pill::<S>(name, look));
    [
        foot_place("seeking-place", seeking, look.space(JUMP_INSET)),
        foot_place(
            "saved-place",
            saved,
            style.insets_pt[1] + look.space(JUMP_INSET),
        ),
    ]
}

/// A round glass button holding `glyph`, named `label`.
fn round_button(key: &'static str, glyph: &'static rune::Icon, label: &str, look: &Look) -> El {
    row()
        .key(key)
        .size(JUMP_BUTTON_PT, JUMP_BUTTON_PT)
        .center()
        .radius(JUMP_BUTTON_PT / 2.0)
        .pill_surface(look)
        .role("button")
        .label(label.to_owned())
        .focusable(true)
        .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
        .child(
            icon(glyph, JUMP_ICON_PT)
                .color(look.palette.text_secondary)
                .a11y_hidden(),
        )
}

/// "Loading earlier unread messages…" with Cancel, at the timeline's foot,
/// while ⌛ pages toward the block.
fn seeking_pill<S: TimelineHost>(key: TimelineKey, look: &Look) -> El {
    let cancel = text(strings::seek_cancel())
        .key("seek-cancel")
        .font(look.font(TYPE_SMALL_MEDIUM))
        .color(look.palette.link)
        .role("button")
        .focusable(true)
        .radius(look.radius(RADIUS_CONTROL))
        .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
        .on_press(move |host: &mut S| host.seek_cancelled(key));
    row()
        .key("seeking")
        .h(look.space(HEADER_PILL_HEIGHT))
        .px(look.space(SPACE_LG))
        .gap(look.space(SPACE_LG))
        .center_y()
        .radius(look.radius(RADIUS_PILL))
        .pill_surface(look)
        .role("status")
        .live_region(rune::LiveRegion::Polite)
        .child(
            icon(&SPINNER, SPINNER_PT)
                .color(look.palette.text_secondary)
                .looping(LoopSpec::rotation(SPINNER_PERIOD_S))
                .a11y_hidden(),
        )
        .child(
            text(strings::seeking())
                .font(look.font(TYPE_SMALL))
                .color(look.palette.text_primary),
        )
        .child(cancel)
}

/// The pill a save ends with (§14.7), in the seek pill's shape, for the foot of the timeline
/// (or of the viewer, while it is open): "Saved praia.jpg" and Show in folder.
pub(crate) fn saved_pill<S: TimelineHost>(name: &str, look: &Look) -> El {
    let show = text(strings::saved_show())
        .key("saved-show")
        .font(look.font(TYPE_SMALL_MEDIUM))
        .color(look.palette.link)
        .role("button")
        .focusable(true)
        .radius(look.radius(RADIUS_CONTROL))
        .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
        .on_press(|host: &mut S, tx: &mut rune::Tx| host.saved_pill_shown(tx));
    row()
        .key("saved-pill")
        .h(look.space(HEADER_PILL_HEIGHT))
        .px(look.space(SPACE_LG))
        .gap(look.space(SPACE_LG))
        .center_y()
        .radius(look.radius(RADIUS_PILL))
        .pill_surface(look)
        .role("status")
        .live_region(rune::LiveRegion::Polite)
        .child(
            text(strings::saved_pill(name))
                .font(look.font(TYPE_SMALL))
                .color(look.palette.text_primary),
        )
        .child(show)
}

/// Where a pill at the foot shows (`key`), centred `bottom_pt` over the bottom edge, with `pill`
/// in it while it shows.
///
/// It stays, shown or not, and never fades: a fading place would put the glass pill in a layer
/// of its own, away from what is behind it, where it draws solid. So the pill is what leaves,
/// fading out with its own lens. Empty, it draws nothing, takes no pointer and is not read.
pub(crate) fn foot_place(key: &'static str, pill: Option<El>, bottom_pt: f32) -> El {
    let place = row()
        .key(key)
        .pin(Some(0.0), None, Some(0.0), Some(bottom_pt))
        .justify_center()
        .transition(Transition::identity());
    match pill {
        Some(pill) => place.child(pill),
        None => place.a11y_hidden(),
    }
}
