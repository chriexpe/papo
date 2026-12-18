//! The card's destination uses the same navigation and secondary menu as an inline link.

use papo_sdk_ui::LinkCard;
use rune::{El, icon, row, text};

use super::view::card_key;
use crate::design::{
    CARD_ADDRESS_HEIGHT_PT, CARD_ADDRESS_ICON_PT, FOCUS_RING_PT, Look, PROVIDER_LINE_GAP_PT,
    TYPE_CODE, TYPE_SMALL_MEDIUM,
};
use crate::icons::LINK;
use crate::message_media::received::{MediaAt, MediaStyle};
use crate::strings;
use crate::timeline::{TimelineHost, TimelineKey, content::Press};

pub(super) fn line<S: TimelineHost>(
    key: TimelineKey,
    at: MediaAt,
    card: &LinkCard,
    style: &MediaStyle,
    look: &Look,
) -> Option<El> {
    let destination = style.displayed_links().address(card)?;
    let page = card.page.as_ref()?;
    let mut line = row()
        .w_full()
        .min_h(CARD_ADDRESS_HEIGHT_PT)
        .items_center()
        .key(format!("{}-address", card_key(at)))
        .role("link")
        .label(strings::card_address(&destination.host))
        .child(icon(&LINK, CARD_ADDRESS_ICON_PT).color(look.palette.text_muted))
        .child(
            text(destination.host)
                .pl(PROVIDER_LINE_GAP_PT)
                .font(look.font(TYPE_SMALL_MEDIUM.mono()))
                .color(look.palette.text_secondary)
                .wrap_anywhere(),
        )
        .child(
            text(destination.rest)
                .grow(1.0)
                .min_w(0.0)
                .truncate()
                .font(look.font(TYPE_CODE))
                .color(look.palette.text_muted),
        );
    if style.interactive {
        let url = page.address.clone();
        let menu = url.clone();
        line = line
            .focusable(true)
            .help(url.clone())
            .focus_ring(FOCUS_RING_PT.0, FOCUS_RING_PT.1, look.palette.focus_ring)
            .on_press(move |host: &mut S, tx: &mut rune::Tx| {
                host.content_pressed(key, at.message, Press::Url(url.clone()), tx);
            })
            .on_secondary_press(move |host: &mut S, press, tx| {
                host.link_menu_requested(key, at.message, menu.clone(), [press.x, press.y], tx);
            });
    }
    Some(line)
}
