//! The menu bar's icon from the shell's side on macOS (`docs/papo-desktop.md`, D12
//! decided): Show in the menu bar makes it or takes it away at once. Closing the
//! window hides it to the Dock either way (`system_tray::DOCK_REOPENS`).
//!
//! Owns when the icon exists. `AppKit` makes status items on the main thread only,
//! so it is made here, from a shell update, never on the tray's start thread; what
//! a click does and what the icon shows are `system_tray`'s.

use rune::AppHandle;

use super::Shell;
use super::system_tray::Icon;

impl Shell {
    /// The app is up: keeps `app` to make the icon with, and makes it while
    /// Show in the menu bar is on.
    pub(crate) fn start_menu_bar(&mut self, app: &AppHandle<Shell>) {
        self.tray.maker = Some(app.clone());
        self.follow_menu_bar_setting();
    }

    /// Makes the icon, or drops it (which takes it out of the menu bar), as
    /// Show in the menu bar now says.
    pub(crate) fn follow_menu_bar_setting(&mut self) {
        let step = step(&self.tray.icon, self.general.settings().menu_bar_icon);
        if step == Step::Keep {
            return;
        }
        let Some(app) = self.tray.maker.clone() else {
            return;
        };
        let tray = match step {
            Step::Make => crate::system_tray::start(&app),
            Step::Drop | Step::Keep => None,
        };
        self.adopt_tray(tray, &app);
    }
}

/// What Show in the menu bar asks of the icon as it is.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Step {
    Keep,
    Make,
    Drop,
}

/// The step from `icon` to what `wanted` says: an icon still being made (at
/// start) is settled either way, so it is made or marked missing.
fn step(icon: &Icon, wanted: bool) -> Step {
    match (icon, wanted) {
        (Icon::Made(_), true) | (Icon::Missing, false) => Step::Keep,
        (Icon::Making | Icon::Missing, true) => Step::Make,
        (Icon::Making | Icon::Made(_), false) => Step::Drop,
    }
}

#[cfg(test)]
mod tests {
    //! Show in the menu bar against every state of the icon.

    use super::{Icon, Step, step};

    #[test]
    fn the_icon_is_made_or_dropped_only_when_the_setting_and_the_icon_differ() {
        assert_eq!(step(&Icon::Made(None), true), Step::Keep);
        assert_eq!(step(&Icon::Missing, false), Step::Keep);
        assert_eq!(step(&Icon::Making, true), Step::Make);
        assert_eq!(step(&Icon::Missing, true), Step::Make);
        assert_eq!(step(&Icon::Made(None), false), Step::Drop);
        assert_eq!(step(&Icon::Making, false), Step::Drop);
    }
}
