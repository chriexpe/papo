//! The Dock icon's badge (macOS; Settings › Notifications › Dock badge): what every account has
//! unread, as the person's choice shows it (`dock_badge`), set on the Dock whenever it changes.
//!
//! Owns setting the badge and remembering what the Dock shows. The unread sum is `badges`'; the
//! menu bar's icon is `system_tray`'s.

use rune::taskbar::{AppBadge, set_badge};

use super::Shell;
use crate::badges::Badge;

impl Shell {
    /// Keeps the Dock's badge in step with what every account has unread and the Dock badge
    /// choice. The Dock is changed only when what it should show changed; a refusal (before
    /// `AppKit` runs, or off the main thread) is logged, and the next change tries again.
    pub(crate) fn sync_dock_badge(&mut self) {
        let unread = Badge::sum(self.nav.servers().account_badges.values().copied());
        let wanted = self.general.settings().dock_badge.shows(unread);
        if self.tray.dock == DockShown::Set(wanted) {
            return;
        }
        match set_badge(wanted) {
            Ok(()) => self.tray.dock = DockShown::Set(wanted),
            Err(error) => log::warn!("the Dock badge was not changed: {error}"),
        }
    }
}

/// What the Dock's badge shows, as Papo last set it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum DockShown {
    /// Papo hasn't set it yet (or every attempt was refused).
    #[default]
    NotSet,
    /// Set to this; `None` shows no badge.
    Set(Option<AppBadge>),
}
