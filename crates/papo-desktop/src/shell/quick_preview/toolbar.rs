//! Reader actions. Copy feedback is local to the open reader and action.
use super::{Reader, Shell};
use crate::design::{
    FOCUS_RING_PT, Look, PILL_BUTTON_PT, PILL_ICON_PT, SPACE_LG, SPACE_SM, TYPE_BODY_STRONG,
    TYPE_CODE,
};
use crate::timeline::TimelineKey;
use crate::tooltip::Tooltipped;
use crate::{icons, link_cards, strings};
use papo_sdk_ui::LinkCard;
use rune::{El, Icon, Tx, el, icon, row, text};
const CONFIRM_S: f64 = 1.5;

pub(super) fn toolbar(card: &LinkCard, reader: &Reader, look: &Look) -> El {
    let title = card
        .provider
        .as_deref()
        .or_else(|| card.page.as_ref().map(|page| page.host.as_str()))
        .unwrap_or_else(|| strings::embed_quick_preview());
    let mut bar = row()
        .w_full()
        .h(crate::design::READER_HEADER_PT)
        .items_center()
        .pl(look.space(SPACE_LG))
        .pr(look.space(SPACE_SM))
        .gap(look.space(SPACE_SM))
        .child(link_cards::provider_marks::letter_tile(
            title,
            look.palette.line_strong,
        ))
        .child(
            text(title.to_owned())
                .font(look.font(TYPE_BODY_STRONG))
                .color(look.palette.text_primary)
                .truncate()
                .min_w(0.0),
        );
    if let Some(page) = &card.page
        && !title.eq_ignore_ascii_case(&page.host)
    {
        bar = bar.child(
            text(page.host.clone())
                .grow(1.0)
                .min_w(0.0)
                .truncate()
                .font(look.font(TYPE_CODE))
                .color(look.palette.text_muted),
        );
    } else {
        bar = bar.child(el().grow(1.0));
    }
    if let Some(words) = card.copy_text() {
        bar = bar.child(copy_button(
            "quick-preview-copy-text",
            strings::embed_copy_text(),
            &icons::COPY,
            words,
            reader,
            look,
        ));
    }
    if let Some(page) = &card.page {
        let address = page.address.clone();
        let key = TimelineKey {
            account: reader.at.account,
            channel: reader.at.channel,
        };
        bar = bar
            .child(copy_button(
                "quick-preview-copy",
                strings::link_menu_copy(),
                &icons::LINK,
                address.clone(),
                reader,
                look,
            ))
            .child(
                button(
                    "quick-preview-open",
                    strings::embed_open_browser(),
                    &icons::EXTERNAL,
                    look,
                )
                .on_press(move |shell: &mut Shell, tx: &mut Tx| {
                    shell.link_pressed(key, address.clone(), tx);
                }),
            );
    }
    bar.child(
        button("quick-preview-close", strings::close(), &icons::X, look)
            .on_press(Shell::dismiss_reader),
    )
}

fn copy_button(
    key: &'static str,
    label: &'static str,
    symbol: &'static Icon,
    value: String,
    reader: &Reader,
    look: &Look,
) -> El {
    let copied = reader.copied.is_some_and(|(action, _)| action == key);
    let (name, icon) = if copied {
        (strings::code_copied(), &icons::CHECK)
    } else {
        (label, symbol)
    };
    button(key, name, icon, look).on_press(move |shell: &mut Shell, tx: &mut Tx| {
        tx.copy(value.clone());
        if let Some(reader) = &mut shell.content.preview {
            reader.copied = Some((key, tx.clock() + CONFIRM_S));
            tx.wake_after(std::time::Duration::from_secs_f64(CONFIRM_S));
        }
    })
}

fn button(key: &'static str, label: &'static str, symbol: &'static Icon, look: &Look) -> El {
    el().size(PILL_BUTTON_PT, PILL_BUTTON_PT)
        .center()
        .radius(crate::shell::header::header_button_radius(look))
        .hover(look.on_pill(look.palette.surface_pill_hover))
        .role("button")
        .label(label)
        .tooltip::<Shell>(key, label, &[])
        .focusable(true)
        .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
        .child(icon(symbol, PILL_ICON_PT).color(look.palette.text_secondary))
}
