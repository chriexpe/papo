//! Windows registers the current executable with its login argument in the user’s Run key.
//! macOS: Start at login through the system's login items (`SMAppService`, Rune's
//! `login_item`), as a `LaunchAgent` the app bundle carries
//! (`Contents/Library/LaunchAgents/`, from `packaging/macos/`) whose arguments hold
//! [`super::AT_LOGIN_ARG`], so Start with the window hidden applies to that launch alone.
//! macOS can hold it until the person allows it in System Settings › Login Items.
//!
//! Owns the agent's name and reading the system's answer. Every call blocks (an IPC to the
//! system): callers run it off the UI thread. An unbundled build (`cargo run`) has no agent,
//! so Papo can't start at login there and the row is hidden.

use rune::login_item::{self, LoginItemOptions, LoginItemStatus};

use super::{AutostartError, Holds};

/// The `LaunchAgent`'s file name inside the bundle.
#[cfg(target_os = "macos")]
pub(crate) const AGENT_PLIST: &str = "io.github.chriexpe.Papo.LoginItem.plist";

#[cfg(target_os = "windows")]
fn options() -> LoginItemOptions {
    LoginItemOptions::new()
        .app_id(crate::window::APP_ID)
        .display_name("Papo")
        .arg(super::AT_LOGIN_ARG)
}

#[cfg(target_os = "macos")]
fn options() -> LoginItemOptions {
    LoginItemOptions::new().macos_agent_plist(AGENT_PLIST)
}

/// What holds now; none where Papo can't start at login (no agent in the bundle, or a macOS
/// before 13).
pub(crate) fn read() -> Option<Holds> {
    holds(login_item::status_with(&options()))
}

/// Registers the agent (`on`) or unregisters it; what holds afterwards.
pub(crate) fn set(on: bool) -> Result<Holds, AutostartError> {
    let status = if on {
        login_item::enable_with(&options())
    } else {
        login_item::disable_with(&options())
    }
    .map_err(AutostartError::LoginItem)?;
    holds(status).ok_or(AutostartError::LoginItemMissing)
}

/// The system's status as the row shows it.
fn holds(status: LoginItemStatus) -> Option<Holds> {
    match status {
        LoginItemStatus::Enabled => Some(Holds::On),
        LoginItemStatus::Disabled => Some(Holds::Off),
        LoginItemStatus::RequiresApproval => Some(Holds::WaitingForApproval),
        LoginItemStatus::NotFound | LoginItemStatus::Unsupported => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_system_s_answers_map_to_the_row_s() {
        assert_eq!(holds(LoginItemStatus::Enabled), Some(Holds::On));
        assert_eq!(holds(LoginItemStatus::Disabled), Some(Holds::Off));
        assert_eq!(
            holds(LoginItemStatus::RequiresApproval),
            Some(Holds::WaitingForApproval)
        );
        assert_eq!(holds(LoginItemStatus::NotFound), None);
        assert_eq!(holds(LoginItemStatus::Unsupported), None);
    }
}
