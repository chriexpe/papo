//! A card's text as Quick Preview shows it (`papo-link-cards-design.md` §3.2): whole, with its
//! paragraphs, selectable, and its web addresses working links that open by §9's link rules,
//! as a message's bare addresses do (the SDK finds them by the same rules). Pure.

use rune::{El, Link, LinkPaint, Span, rich};

use crate::design::{LINK_UNDERLINE_ALPHA, Look};
use crate::message_media::received::MediaAt;
use crate::timeline::content::Press;
use crate::timeline::{TimelineHost, TimelineKey};

/// `value` as selectable text in `text.primary` (the caller sets the font), its addresses in
/// `link`, underlined at 40 %, opened by the message's link rules.
pub(crate) fn prose<S: TimelineHost>(value: &str, at: MediaAt, look: &Look) -> El {
    let ink = look.palette.link;
    let whole = LinkPaint::new().underline(ink);
    let addresses = papo_sdk_ui::message_content::web_addresses(value);
    let spans = addresses
        .iter()
        .map(|(range, _)| {
            Span::new(range.start, range.end)
                .color(ink)
                .underline(ink.alpha(LINK_UNDERLINE_ALPHA))
        })
        .collect();
    let mut words = rich(value.to_owned(), spans)
        .w_full()
        .color(look.palette.text_primary)
        .selectable(true)
        .selection_color(look.palette.text_selection);
    if addresses.is_empty() {
        return words;
    }
    for (range, url) in addresses {
        words = words.link(
            Link::new(range, Press::Url(url.clone()).id())
                .hover(whole)
                .focused(whole)
                .help(url),
        );
    }
    let key = TimelineKey {
        account: at.account,
        channel: at.channel,
    };
    words.on_link(move |host: &mut S, id: &str, tx| {
        if let Some(press) = Press::parse(id) {
            host.content_pressed(key, at.message, press, tx);
        }
    })
}
