//! Links that have a card (Settings › Conversations, beside Show link previews;
//! `docs/papo-link-cards-design.md` §2.1): Whole, One line or In the card. A device setting,
//! like Embed size. Owns its saved form and its names; what it changes is the SDK's
//! (`papo_sdk_ui::card_link_content`, `card_address`) and the timeline's.

use papo_sdk_ui::CardLinkSetting;

use crate::strings;

/// Every choice, in the menu's order.
pub(crate) const ALL: [CardLinkSetting; 3] = [
    CardLinkSetting::Whole,
    CardLinkSetting::OneLine,
    CardLinkSetting::InCard,
];

/// How `choice` is saved.
pub(crate) fn saved(choice: CardLinkSetting) -> &'static str {
    match choice {
        CardLinkSetting::Whole => "whole",
        CardLinkSetting::OneLine => "one_line",
        CardLinkSetting::InCard => "in_card",
    }
}

/// The choice saved as `saved`, when it is one.
pub(crate) fn of_saved(saved_as: &str) -> Option<CardLinkSetting> {
    ALL.into_iter().find(|choice| saved(*choice) == saved_as)
}

/// `choice`'s name, on its row and in its menu.
pub(crate) fn name(choice: CardLinkSetting) -> &'static str {
    match choice {
        CardLinkSetting::Whole => strings::settings_card_link_whole(),
        CardLinkSetting::OneLine => strings::settings_card_link_one_line(),
        CardLinkSetting::InCard => strings::settings_card_link_in_card(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_choice_reads_back_as_saved() {
        for choice in ALL {
            assert_eq!(of_saved(saved(choice)), Some(choice));
        }
        assert_eq!(of_saved("hidden"), None);
    }

    #[test]
    fn in_the_card_is_the_default() {
        assert_eq!(CardLinkSetting::default(), CardLinkSetting::InCard);
    }
}
