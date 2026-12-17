//! The address line that ends a card under Links that have a card › In the card
//! (`papo-link-cards-design.md` §2.1): the card is the link now, so it says where it leads.
//! The `link` icon, then the address without its scheme in JetBrains Mono: the host at 500 in
//! `text.secondary`, never cut, the rest in `text.muted`, cut at its end. Neither underlined
//! nor in the accent. A press opens it by §9's link rules; a secondary press opens the link
//! menu. Which cards have one and its parts are the SDK's (`papo_sdk_ui::card_address`).

use papo_sdk_ui::CardAddress;
use rune::{El, icon, row, text};

use crate::design::{
    ADDRESS_ICON_GAP_PT, ADDRESS_ICON_PT, ADDRESS_LINE_PT, Look, TYPE_CODE, TYPE_SMALL_MEDIUM,
};
use crate::icons::LINK;
use crate::message_media::received::{MediaAt, MediaStyle};
use crate::strings;
use crate::timeline::content::Press;
use crate::timeline::{TimelineHost, TimelineKey};

/// The address line for `address`, at the card at `at`.
pub(crate) fn address_line<S: TimelineHost>(
    at: MediaAt,
    address: &CardAddress,
    style: &MediaStyle,
    look: &Look,
) -> El {
    let host = text(address.host.clone())
        .font(look.font(TYPE_SMALL_MEDIUM.mono()))
        .color(look.palette.text_secondary)
        .shrink_by(0.0);
    let rest = text(address.rest.clone())
        .font(look.font(TYPE_CODE))
        .color(look.palette.text_muted)
        .truncate()
        .min_w(0.0);
    let mut line = row()
        .key(format!("{}-address", super::view::card_key(at)))
        .w_full()
        .h(ADDRESS_LINE_PT)
        .items_center()
        .child(
            icon(&LINK, ADDRESS_ICON_PT)
                .color(look.palette.text_muted)
                .mr(ADDRESS_ICON_GAP_PT),
        )
        .child(host)
        .child(rest)
        .role("link")
        .label(strings::card_address_label(&address.host));
    // Inside a confirmation the message only shows: no link opens there.
    if !style.interactive {
        return line;
    }
    let key = TimelineKey {
        account: at.account,
        channel: at.channel,
    };
    let message = at.message;
    let opened = address.address.clone();
    let menu = address.address.clone();
    // A pointer's control, as the message's links are: the keyboard opens the same link from
    // the message's menu (§15.6), so it takes no focus and leaves the message's.
    line = line
        .preserve_focus_on_press(true)
        .on_press(move |host: &mut S, tx: &mut rune::Tx| {
            host.content_pressed(key, message, Press::Url(opened.clone()), tx);
        })
        .on_secondary_press(move |host: &mut S, press, tx| {
            host.link_menu_requested(key, message, menu.clone(), [press.x, press.y], tx);
        });
    line
}
