//! Quick Preview's header (`papo-link-cards-design.md` §3.2, §3.3): 44 tall, the provider's
//! 16 pt favicon (its letter tile: the server relays none), its name at 600 and the page's
//! host in mono `text.muted`; then Copy text (Christian's addition of 2026-12-16), Copy link,
//! Open in browser and Close as 28 pt buttons with 18 pt icons. A copy's icon turns to a
//! check for 1.5 s and says what it copied; Open in browser follows §9's link rules.

use std::time::Duration;

use papo_sdk_ui::LinkCard;
use rune::{El, Icon, Tx, el, icon, row, text};

use super::{Reader, Shell};
use crate::design::{
    COPIED_FOR_S, FOCUS_RING_PT, Look, PILL_BUTTON_PT, PILL_ICON_PT, READER_FAVICON_PT,
    READER_HEADER_PT, SPACE_SM, TYPE_BODY_STRONG, TYPE_CODE,
};
use crate::icons::{CHECK, COPY, EXTERNAL, LINK, X};
use crate::link_cards::head::provider_name;
use crate::link_cards::provider_marks::letter_tile_sized;
use crate::strings;
use crate::timeline::TimelineKey;
use crate::tooltip::Tooltipped;

/// What a copy button copied, while its check shows.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Copied {
    Text,
    Link,
}

/// The header row.
pub(super) fn header(card: &LinkCard, reader: &Reader, look: &Look) -> El {
    let palette = look.palette;
    let name = provider_name(card).unwrap_or_default();
    let mut bar = row()
        .w_full()
        .h(READER_HEADER_PT)
        .items_center()
        .pl(crate::design::READER_PAD_PT.1)
        .pr(look.space(SPACE_SM) * 2.0)
        .gap(look.space(SPACE_SM) * 2.0)
        .child(letter_tile_sized(
            &name,
            palette.line_strong,
            READER_FAVICON_PT,
        ))
        .child(
            text(name.clone())
                .font(look.font(TYPE_BODY_STRONG))
                .color(palette.text_primary)
                .truncate()
                .min_w(0.0)
                .shrink(),
        );
    let host = card
        .page
        .as_ref()
        .map(|page| page.host.clone())
        .filter(|host| !host.eq_ignore_ascii_case(&name));
    bar = bar.child(
        text(host.unwrap_or_default())
            .font(look.font(TYPE_CODE))
            .color(palette.text_muted)
            .truncate()
            .grow(1.0)
            .min_w(0.0),
    );
    if let Some(words) = card.copy_text() {
        bar = bar.child(copy_button(Copied::Text, words, reader, look));
    }
    if let Some(page) = &card.page {
        let address = page.address.clone();
        let key = TimelineKey {
            account: reader.at.account,
            channel: reader.at.channel,
        };
        bar = bar
            .child(copy_button(Copied::Link, address.clone(), reader, look))
            .child(
                button(
                    "quick-preview-open",
                    strings::embed_open_browser(),
                    &EXTERNAL,
                    look,
                )
                .on_press(move |shell: &mut Shell, tx: &mut Tx| {
                    shell.link_pressed(key, address.clone(), tx);
                }),
            );
    }
    bar.child(
        button("quick-preview-close", strings::preview_close(), &X, look)
            .on_press(Shell::dismiss_reader),
    )
}

/// Copy text or Copy link: `value` to the clipboard, then its check.
fn copy_button(what: Copied, value: String, reader: &Reader, look: &Look) -> El {
    let (key, label, done, symbol) = match what {
        Copied::Text => (
            "quick-preview-copy-text",
            strings::preview_copy_text(),
            strings::preview_text_copied(),
            &COPY,
        ),
        Copied::Link => (
            "quick-preview-copy-link",
            strings::link_menu_copy(),
            strings::preview_copied(),
            &LINK,
        ),
    };
    let copied = reader.copied.is_some_and(|(shown, _)| shown == what);
    let (label, symbol) = if copied {
        (done, &CHECK)
    } else {
        (label, symbol)
    };
    button(key, label, symbol, look).on_press(move |shell: &mut Shell, tx: &mut Tx| {
        tx.copy(value.clone());
        if let Some(reader) = &mut shell.content.reader {
            reader.copied = Some((what, tx.clock() + COPIED_FOR_S));
            tx.wake_after(Duration::from_secs_f64(COPIED_FOR_S));
        }
    })
}

/// Ends a copy's check whose moment is over; returns whether one ended.
pub(super) fn end_copied(shell: &mut Shell, clock_s: f64) -> bool {
    let Some(reader) = &mut shell.content.reader else {
        return false;
    };
    let over = reader.copied.is_some_and(|(_, until_s)| clock_s >= until_s);
    if over {
        reader.copied = None;
    }
    over
}

/// A 28 pt header button with its 18 pt icon, named `label` and with it as its tooltip.
fn button(key: &'static str, label: &'static str, symbol: &'static Icon, look: &Look) -> El {
    el().key(key)
        .size(PILL_BUTTON_PT, PILL_BUTTON_PT)
        .center()
        .radius(super::super::header::header_button_radius(look))
        .hover(look.on_pill(look.palette.surface_pill_hover))
        .role("button")
        .label(label)
        .tooltip::<Shell>(key, label, &[])
        .focusable(true)
        .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
        .child(icon(symbol, PILL_ICON_PT).color(look.palette.text_secondary))
}
