//! Start at login (`docs/design.md` §8, General › System; §6): inside
//! Flatpak through the Background portal (`portal`), which writes the
//! autostart entry for the sandbox and may ask the person first; outside it
//! through an XDG autostart entry (`entry`). Either way a launch at login
//! carries [`AT_LOGIN_ARG`], so Start in the tray applies to that launch
//! alone.
//!
//! Owns where the setting lives, writing it, and reading it back where it
//! can be read: outside Flatpak the entry is the setting; inside, the
//! sandbox can't see the entry, so the shell keeps the portal's last answer.
//! The rows are `settings`'; the hidden start is `lib`'s.

mod entry;
#[cfg(any(target_os = "macos", target_os = "windows"))]
mod login_item;
mod portal;

use std::ffi::OsStr;
use std::path::{Path, PathBuf};

/// The argument a launch at login carries.
pub(crate) const AT_LOGIN_ARG: &str = "--at-login";

/// Where starting at login is set.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum Place {
    /// Inside Flatpak: the Background portal.
    Portal,
    /// Outside it: this autostart entry.
    #[cfg_attr(
        all(any(target_os = "macos", target_os = "windows"), not(test)),
        expect(dead_code, reason = "macOS and Windows use system login items")
    )]
    Entry(PathBuf),
    /// macOS and Windows: the system's login items (`login_item`).
    #[cfg(any(target_os = "macos", target_os = "windows"))]
    LoginItem,
}

/// What holds after a change, or as the system says.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Holds {
    Off,
    On,
    /// Registered but disabled by the person in system settings.
    WaitingForApproval,
}

impl Holds {
    /// Whether the row shows it on.
    pub(crate) fn shown_on(self) -> bool {
        self != Holds::Off
    }

    fn of(on: bool) -> Holds {
        if on { Holds::On } else { Holds::Off }
    }
}

/// Why starting at login could not be set.
#[derive(Debug)]
pub(crate) enum AutostartError {
    Entry(std::io::Error),
    /// This binary's path can't be written in an entry's `Exec` (not UTF-8,
    /// or holding a control character).
    UnwritablePath,
    Portal(zbus::Error),
    /// The portal answered that the request failed, or granted it without
    /// saying what holds.
    PortalFailed,
    /// The portal gave no answer in time.
    PortalSilent,
    /// The system's login items refused the change.
    #[cfg(any(target_os = "macos", target_os = "windows"))]
    LoginItem(rune::login_item::LoginItemError),
    /// macOS found no login item to register (an unbundled build), or the call ended early.
    #[cfg(any(target_os = "macos", target_os = "windows"))]
    LoginItemMissing,
}

impl std::fmt::Display for AutostartError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            AutostartError::Entry(error) => write!(f, "the autostart entry: {error}"),
            AutostartError::UnwritablePath => {
                f.write_str("this binary's path can't be written in an autostart entry")
            }
            AutostartError::Portal(error) => write!(f, "the Background portal: {error}"),
            AutostartError::PortalFailed => f.write_str("the Background portal's request failed"),
            AutostartError::PortalSilent => f.write_str("the Background portal did not answer"),
            #[cfg(any(target_os = "macos", target_os = "windows"))]
            AutostartError::LoginItem(error) => write!(f, "the login item: {error}"),
            #[cfg(any(target_os = "macos", target_os = "windows"))]
            AutostartError::LoginItemMissing => f.write_str("there is no login item to register"),
        }
    }
}

impl From<std::io::Error> for AutostartError {
    fn from(error: std::io::Error) -> AutostartError {
        AutostartError::Entry(error)
    }
}

impl From<zbus::Error> for AutostartError {
    fn from(error: zbus::Error) -> AutostartError {
        AutostartError::Portal(error)
    }
}

/// Where this process sets starting at login; none when it has nowhere to
/// (outside Flatpak, without a configuration folder).
#[cfg_attr(
    any(target_os = "macos", target_os = "windows"),
    expect(
        clippy::unnecessary_wraps,
        reason = "macOS and Windows use system login items"
    )
)]
pub(crate) fn place() -> Option<Place> {
    #[cfg(any(target_os = "macos", target_os = "windows"))]
    return Some(Place::LoginItem);
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    place_from(
        crate::sandbox::in_flatpak(),
        crate::config_dir::config_dir(),
    )
}

/// [`place`] from whether the process runs in Flatpak and its
/// configuration folder.
#[cfg(any(not(any(target_os = "macos", target_os = "windows")), test))]
fn place_from(flatpak: bool, config: Option<PathBuf>) -> Option<Place> {
    if flatpak {
        return Some(Place::Portal);
    }
    config.map(|config| Place::Entry(entry::path_in(&config)))
}

/// Whether the autostart entry at `path` starts Papo: there, and not turned
/// off by the desktop's own autostart settings.
pub(crate) fn entry_enabled(path: &Path) -> bool {
    entry::enabled(path)
}

/// Whether `args` (without the program name) carry [`AT_LOGIN_ARG`].
pub(crate) fn launched_at_login<A: AsRef<OsStr>>(args: impl IntoIterator<Item = A>) -> bool {
    args.into_iter().any(|arg| arg.as_ref() == AT_LOGIN_ARG)
}

/// Sets starting at login `on` at `place`; what holds afterwards (the
/// person may say no to the portal, and macOS may wait for their approval).
pub(crate) async fn set(place: &Place, on: bool) -> Result<Holds, AutostartError> {
    match place {
        Place::Entry(path) => {
            entry::set(path, on)?;
            Ok(Holds::of(entry::enabled(path)))
        }
        Place::Portal => {
            let connection = zbus::Connection::session().await?;
            Ok(Holds::of(
                portal::request_background(&connection, on).await?,
            ))
        }
        #[cfg(any(target_os = "macos", target_os = "windows"))]
        Place::LoginItem => tokio::task::spawn_blocking(move || login_item::set(on))
            .await
            .map_err(|_| AutostartError::LoginItemMissing)?,
    }
}

/// macOS: what the system holds for the login item now; none where Papo can't start at
/// login. Blocks: run it off the UI thread.
#[cfg(any(target_os = "macos", target_os = "windows"))]
pub(crate) fn read_login_item() -> Option<Holds> {
    login_item::read()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flatpak_uses_the_portal_and_outside_the_entry_lives_in_the_config_folder() {
        assert_eq!(place_from(true, None), Some(Place::Portal));
        assert_eq!(
            place_from(false, Some(PathBuf::from("/c"))),
            Some(Place::Entry(PathBuf::from(
                "/c/autostart/io.github.chriexpe.Papo.desktop"
            )))
        );
        assert_eq!(place_from(false, None), None);
    }

    #[test]
    fn only_the_exact_argument_is_a_start_at_login() {
        assert!(launched_at_login(["--at-login"]));
        assert!(!launched_at_login(["--at-login=no", "x"]));
        assert!(!launched_at_login(Vec::<String>::new()));
    }
}
