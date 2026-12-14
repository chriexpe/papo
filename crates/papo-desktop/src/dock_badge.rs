//! Dock badge (Settings › Notifications on macOS; `docs/design.md`, D12, Christian 2026-12-12):
//! what the Dock icon carries for what every account has unread. Count, else dot (the default)
//! puts the number of mentions and direct messages on it, else a dot while anything is unread,
//! as the menu bar's icon does; Count only, Dot only and Off are the other three.
//!
//! Owns the choice, its saved form and what each choice shows for an unread sum. The unread
//! sum is `badges`'; setting it on the Dock is the shell's (`shell/dock_badge`).

use rune::taskbar::AppBadge;

use crate::badges::Badge;

/// What the Dock icon carries.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum DockBadge {
    /// The mentions and direct messages counted, else a dot while anything is unread.
    #[default]
    CountElseDot,
    /// The count alone: nothing for unread without mentions.
    CountOnly,
    /// A dot while anything is unread, mentions included.
    DotOnly,
    Off,
}

impl DockBadge {
    /// Every choice, in the menu's order.
    pub(crate) const ALL: [DockBadge; 4] = [
        DockBadge::CountElseDot,
        DockBadge::CountOnly,
        DockBadge::DotOnly,
        DockBadge::Off,
    ];

    /// How it is saved.
    pub(crate) fn saved(self) -> &'static str {
        match self {
            DockBadge::CountElseDot => "count_else_dot",
            DockBadge::CountOnly => "count",
            DockBadge::DotOnly => "dot",
            DockBadge::Off => "off",
        }
    }

    /// The choice saved as `saved`, when it is one.
    pub(crate) fn of_saved(saved: &str) -> Option<DockBadge> {
        DockBadge::ALL
            .into_iter()
            .find(|choice| choice.saved() == saved)
    }

    /// What the Dock shows for `unread`, every account's badges summed; `None` shows nothing.
    /// A count the SDK gives only as a lower bound shows as that number.
    #[cfg_attr(
        not(any(target_os = "macos", target_os = "windows", test)),
        expect(dead_code, reason = "the Dock is macOS's")
    )]
    pub(crate) fn shows(self, unread: Badge) -> Option<AppBadge> {
        let count = unread
            .mentions()
            .map(|count| AppBadge::Count(u32::try_from(count.value()).unwrap_or(u32::MAX)));
        let dot = unread.is_unread().then_some(AppBadge::Dot);
        match self {
            DockBadge::CountElseDot => count.or(dot),
            DockBadge::CountOnly => count,
            DockBadge::DotOnly => dot,
            DockBadge::Off => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use papo_sdk::UnreadCount;

    use super::*;

    #[test]
    fn each_choice_reads_back_from_its_saved_form() {
        for choice in DockBadge::ALL {
            assert_eq!(DockBadge::of_saved(choice.saved()), Some(choice));
        }
        assert_eq!(DockBadge::of_saved("badge"), None);
        assert_eq!(DockBadge::default(), DockBadge::CountElseDot);
    }

    #[test]
    fn count_else_dot_counts_mentions_and_dots_other_unread() {
        let mentions = Badge::new(Some(true), UnreadCount::Exact(3));
        let unread = Badge::new(Some(true), UnreadCount::Exact(0));
        let read = Badge::new(Some(false), UnreadCount::Exact(0));
        let choice = DockBadge::CountElseDot;
        assert_eq!(choice.shows(mentions), Some(AppBadge::Count(3)));
        assert_eq!(choice.shows(unread), Some(AppBadge::Dot));
        assert_eq!(choice.shows(read), None);
    }

    #[test]
    fn the_other_choices_keep_only_their_part() {
        let mentions = Badge::new(Some(true), UnreadCount::Exact(3));
        let unread = Badge::new(Some(true), UnreadCount::Exact(0));
        assert_eq!(
            DockBadge::CountOnly.shows(mentions),
            Some(AppBadge::Count(3))
        );
        assert_eq!(DockBadge::CountOnly.shows(unread), None);
        assert_eq!(DockBadge::DotOnly.shows(mentions), Some(AppBadge::Dot));
        assert_eq!(DockBadge::DotOnly.shows(unread), Some(AppBadge::Dot));
        assert_eq!(DockBadge::Off.shows(mentions), None);
    }

    #[test]
    fn a_lower_bound_shows_its_number() {
        let at_least = Badge::new(Some(true), UnreadCount::AtLeast(5));
        assert_eq!(
            DockBadge::CountElseDot.shows(at_least),
            Some(AppBadge::Count(5))
        );
    }
}
