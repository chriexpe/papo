//! Whether macOS lets Papo use the camera or the microphone, and asking it (`AVFoundation`).
//! macOS asks the person the first time an app asks, then keeps the answer until they change it
//! in System Settings. An app it refused still opens the microphone, and hears silence: so Papo asks
//! before it opens one, and says so when refused, instead of sending silence unknowingly.
//!
//! Owns reading and asking; what waits for the answer, and what a refusal says, are the shell's.
#![expect(unsafe_code, reason = "`AVFoundation` calls through objc2")]

use std::future::Future;
use std::sync::{Mutex, PoisonError};

use objc2::runtime::Bool;
use objc2_av_foundation::{
    AVAuthorizationStatus, AVCaptureDevice, AVMediaType, AVMediaTypeAudio, AVMediaTypeVideo,
};
use tokio::sync::oneshot;

/// A device macOS guards.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Device {
    Camera,
    Microphone,
}

/// What macOS says of a device.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Access {
    /// Papo may use it.
    Allowed,
    /// Not asked yet: asking shows macOS's question.
    Undecided,
    /// Refused, by the person or by a policy; changed only in System Settings.
    Refused,
}

impl Device {
    /// `AVFoundation`'s name for it; `None` if the system lacks one.
    fn media_type(self) -> Option<&'static AVMediaType> {
        // SAFETY: `AVFoundation`'s constant strings, read once they are linked.
        unsafe {
            match self {
                Device::Camera => AVMediaTypeVideo,
                Device::Microphone => AVMediaTypeAudio,
            }
        }
    }
}

/// What macOS says of `device` now, without asking. Tests never ask the machine they run on
/// (its answer is unknown): there, Papo may.
pub(crate) fn access(device: Device) -> Access {
    if cfg!(test) {
        return Access::Allowed;
    }
    let Some(media_type) = device.media_type() else {
        return Access::Refused;
    };
    // SAFETY: a status read, from any thread.
    let status = unsafe { AVCaptureDevice::authorizationStatusForMediaType(media_type) };
    match status {
        AVAuthorizationStatus::Authorized => Access::Allowed,
        AVAuthorizationStatus::NotDetermined => Access::Undecided,
        _ => Access::Refused,
    }
}

/// Asks macOS for `device`: its question the first time, its kept answer after. Resolves to
/// whether Papo may use it.
pub(crate) fn ask(device: Device) -> impl Future<Output = bool> + Send + 'static {
    let (answered, answer) = oneshot::channel::<bool>();
    let media_type = if cfg!(test) {
        None
    } else {
        device.media_type()
    };
    match media_type {
        Some(media_type) => {
            let answered = Mutex::new(Some(answered));
            let handler = block2::RcBlock::new(move |granted: Bool| {
                let answered = answered
                    .lock()
                    .unwrap_or_else(PoisonError::into_inner)
                    .take();
                if let Some(answered) = answered {
                    let _ = answered.send(granted.as_bool());
                }
            });
            // SAFETY: asking from any thread; `AVFoundation` copies the block and calls it once, on
            // a thread of its own.
            unsafe {
                AVCaptureDevice::requestAccessForMediaType_completionHandler(media_type, &handler);
            }
        }
        // Under test (as for `access`), Papo may.
        None => {
            let _ = answered.send(cfg!(test));
        }
    }
    async move { answer.await.unwrap_or(false) }
}
