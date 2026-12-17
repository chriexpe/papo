//! The link setting and the portrait tile (`papo-link-cards-design.md` §2.1, §4.8 and §7,
//! drafts). The catalog entries are `settings.card_link*` and `card.address`, `card.video`.

use super::{I18N, Key, catalog};

/// "Links that have a card", the setting's row.
pub(crate) fn settings_card_link() -> &'static str {
    text!("settings.card_link")
}

/// The setting's line under its name.
pub(crate) fn settings_card_link_sub() -> &'static str {
    text!("settings.card_link.sub")
}

/// "Whole": a link with a card is drawn whole.
pub(crate) fn settings_card_link_whole() -> &'static str {
    text!("settings.card_link.whole")
}

/// "One line": a link with a card takes one line at most.
pub(crate) fn settings_card_link_one_line() -> &'static str {
    text!("settings.card_link.one_line")
}

/// "In the card": a link alone on its line gives way to its card.
pub(crate) fn settings_card_link_in_card() -> &'static str {
    text!("settings.card_link.in_card")
}

/// A card's address line, spoken: "Open {host}".
pub(crate) fn card_address_label(host: &str) -> String {
    template!("card.address.label", "host" => host)
}

/// A portrait tile's clip, spoken: "Video by {author}, {length}. Open in the viewer"; without
/// an author, "Video, {length}. Open in the viewer".
pub(crate) fn card_video_label(author: Option<&str>, length: &str) -> String {
    if let Some(author) = author {
        template!("card.video.label", "author" => author, "length" => length)
    } else {
        template!("card.video.label_untitled", "length" => length)
    }
}
