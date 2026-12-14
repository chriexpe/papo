//! The System Settings panes Papo sends the person to when the system refused something it needs: the
//! camera, the microphone, recording the screen, or opening at login. The refusal uses the system’s
//! own words and offers the pane that puts it right (as Settings › Notifications does through
//! Rune for notifications).
//!
//! Owns the panes' addresses and opening them; what was refused, and saying so, are each
//! caller's.
#[cfg(all(target_os = "macos", not(test)))]
use objc2_app_kit::NSWorkspace;
#[cfg(all(target_os = "macos", not(test)))]
use objc2_foundation::{NSString, NSURL};

/// A pane of System Settings.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Pane {
    /// Privacy & Security › Camera.
    Camera,
    /// Privacy & Security › Microphone.
    Microphone,
    /// Privacy & Security › Screen & System Audio Recording.
    #[cfg(target_os = "macos")]
    ScreenRecording,
    /// General › Login Items.
    LoginItems,
}

impl Pane {
    #[cfg(windows)]
    fn address(self) -> &'static str {
        match self {
            Pane::Camera => "ms-settings:privacy-webcam",
            Pane::Microphone => "ms-settings:privacy-microphone",
            Pane::LoginItems => "ms-settings:startupapps",
        }
    }

    /// Where System Settings opens on it.
    #[cfg(target_os = "macos")]
    fn address(self) -> &'static str {
        match self {
            Pane::Camera => {
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
            }
            Pane::Microphone => {
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
            }
            Pane::ScreenRecording => {
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
            }
            Pane::LoginItems => "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
        }
    }
}

/// Opens System Settings on `pane`. Tests never open it on the machine they run on: they read
/// what would have opened (`opened`).
pub(crate) fn open(pane: Pane) {
    #[cfg(test)]
    OPENED.set(Some(pane));
    #[cfg(not(test))]
    open_now(pane);
}

/// Hands `pane`'s address to System Settings. A pane that doesn't open is logged: the refusal's
/// words still say where to go.
#[cfg(all(target_os = "macos", not(test)))]
fn open_now(pane: Pane) {
    let address = NSString::from_str(pane.address());
    let Some(url) = NSURL::URLWithString(&address) else {
        log::warn!("System Settings' {pane:?} pane has no address");
        return;
    };
    let opened = NSWorkspace::sharedWorkspace().openURL(&url);
    if !opened {
        log::warn!("System Settings didn't open on its {pane:?} pane");
    }
}

#[cfg(all(windows, not(test)))]
#[expect(unsafe_code, reason = "open a fixed Windows Settings address")]
fn open_now(pane: Pane) {
    use windows::Win32::UI::Shell::ShellExecuteW;
    use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;
    use windows::core::{HSTRING, PCWSTR, w};

    let target = HSTRING::from(pane.address());
    // SAFETY: a fixed, NUL-terminated Settings URI and no extra parameters.
    let opened = unsafe {
        ShellExecuteW(
            None,
            w!("open"),
            &target,
            PCWSTR::null(),
            PCWSTR::null(),
            SW_SHOWNORMAL,
        )
    };
    if opened.0 as isize <= 32 {
        log::warn!("Windows Settings did not open for {pane:?}");
    }
}

#[cfg(test)]
thread_local! {
    /// The pane a test's press would have opened.
    static OPENED: std::cell::Cell<Option<Pane>> = const { std::cell::Cell::new(None) };
}

/// The pane opened since the last call, in tests.
#[cfg(test)]
pub(crate) fn opened() -> Option<Pane> {
    OPENED.take()
}

#[cfg(test)]
mod tests {
    use super::Pane;

    #[cfg(windows)]
    #[test]
    fn each_pane_opens_the_matching_windows_settings_page() {
        assert_eq!(Pane::Camera.address(), "ms-settings:privacy-webcam");
        assert_eq!(Pane::Microphone.address(), "ms-settings:privacy-microphone");
        assert_eq!(Pane::LoginItems.address(), "ms-settings:startupapps");
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn each_pane_is_a_system_settings_address() {
        for pane in [
            Pane::Camera,
            Pane::Microphone,
            Pane::ScreenRecording,
            Pane::LoginItems,
        ] {
            assert!(pane.address().starts_with("x-apple.systempreferences:"));
        }
    }
}
