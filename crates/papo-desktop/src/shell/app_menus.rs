//! The app's menus from the shell's side (`app_menus`): installed once the app runs, made
//! again in a new language, and Bold and Italic picked from the menu.
//!
//! Owns keeping the menus in the language in use; the items are `app_menus`'.

use papo_sdk_ui::message_content::SelectionFormat;
#[cfg(not(target_os = "windows"))]
use rune::AppHandle;
use rune::{MenuError, Tx};

use super::Shell;

impl Shell {
    /// The app runs: keeps `app` to set the menus with, and sets them.
    #[cfg(not(target_os = "windows"))]
    pub(crate) fn start_menus(&mut self, app: &AppHandle<Shell>) {
        self.menus = Some(app.clone());
        self.set_menus();
    }

    /// The language changed: the menus speak it.
    pub(super) fn menus_language_changed(&self) {
        self.set_menus();
    }

    fn set_menus(&self) {
        let Some(app) = &self.menus else {
            return;
        };
        match app.set_menu(crate::app_menus::items()) {
            Ok(()) => {}
            // Linux without a global menu, and other platforms without native menus.
            Err(MenuError::Unsupported) => log::debug!("no native menus here"),
            Err(error) => log::warn!("the menus were not set: {error}"),
        }
    }

    /// Bold or Italic from the menu: as ⌘B or ⌘I in the message field.
    pub(crate) fn format_from_menu(&mut self, format: &SelectionFormat, tx: &mut Tx) {
        if self.composer.wrap(format, true) {
            self.composer_edited(tx);
        }
    }
}
