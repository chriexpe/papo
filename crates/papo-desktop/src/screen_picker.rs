//! The system's own screen picker, per platform (`docs/design.md` §17.2: Share screen opens it,
//! and Papo draws nothing before it): the `ScreenCast` portal where the desktop has one
//! (`portal`, Linux), `ScreenCaptureKit`'s sharing picker on macOS (`mac`), and Windows Graphics Capture on Windows.
//!
//! Owns turning a pick into what the call takes: the screen, and what hears the system stop
//! sharing it (the person stopped it from the system, or the system revoked it). Which call gets
//! it, and when a picker is given up, are the shell's (`shell/call_screen.rs`).

use std::future::Future;

use futures_util::future::BoxFuture;
use tokio::sync::oneshot;

use crate::call::control::SharedScreen;

#[cfg(target_os = "macos")]
mod mac;
#[cfg(target_os = "macos")]
mod mac_callbacks;
#[cfg(target_os = "macos")]
mod mac_output;
#[cfg(not(any(target_os = "macos", windows)))]
mod portal;
#[cfg(windows)]
mod win;

/// What a picker came to.
pub(crate) enum Picked {
    /// A screen, and what hears the system stop sharing it.
    Screen(SharedScreen, Stopping),
    /// The person closed the picker.
    Cancelled,
    /// No picker on this system.
    #[cfg_attr(
        target_os = "macos",
        expect(
            dead_code,
            reason = "macOS 14, which Papo needs, always has its picker"
        )
    )]
    Unreachable,
    /// The system refused capture.
    #[cfg(any(windows, target_os = "macos"))]
    Refused,
    /// The picker or the capture failed.
    Failed,
}

/// Hears the system stop a share, until the call lets go of the screen.
pub(crate) struct Stopping(BoxFuture<'static, bool>);

impl Stopping {
    fn new(stopped: impl Future<Output = bool> + Send + 'static) -> Self {
        Self(Box::pin(stopped))
    }

    /// Resolves `true` once the system stopped the share, or `false` once the call let go of the
    /// screen first.
    pub(crate) async fn stopped(self) -> bool {
        self.0.await
    }
}

/// Opens the system's picker for picker `serial`, which `abandoned` gives up (its dialog goes,
/// and a later answer shares nothing). Called on the window's thread, where macOS presents it;
/// the returned future runs anywhere.
pub(crate) fn pick(
    serial: u64,
    abandoned: oneshot::Receiver<()>,
) -> impl Future<Output = Picked> + Send + 'static {
    #[cfg(windows)]
    {
        let _ = serial;
        win::pick(abandoned)
    }
    #[cfg(target_os = "macos")]
    {
        let _ = serial;
        mac::pick(abandoned)
    }
    #[cfg(not(any(target_os = "macos", windows)))]
    {
        portal::pick(serial, abandoned)
    }
}
