//! Where calls and Test camera get the camera (`docs/design.md` §17.9, §17 Open "Linux
//! plumbing"), in this order:
//!
//! 1. A development build with the `synthetic-camera` feature, run with
//!    `PAPO_SYNTHETIC_CAMERA=1`: `papo-call`'s synthetic camera. Never otherwise: a missing camera
//!    is never quietly replaced by a picture.
//! 2. The Camera portal's `PipeWire` remote, once the person granted access: the chosen camera, or
//!    the remote's default one.
//! 3. Native Linux with portal permission but no `PipeWire` cameras: V4L2 loopback sources.
//! 4. Outside a sandbox, on a desktop without the Camera portal: the system's camera, as before
//!    the portal path.
//!
//! Otherwise there is no camera, and turning it on fails as Unavailable. The engine reads this on
//! its media executor (`MediaDevices::camera`), so nothing here asks: access is asked on a press,
//! by the shell, through `camera_portal`, and the answer is kept here for the app's life (the
//! portal remembers it anyway).
//!
//! Owns the access state, the portal's remote and the chosen camera's id; which camera is chosen
//! and its name are `voice_settings`'.

#[cfg(unix)]
use std::os::fd::{AsFd, OwnedFd};
#[cfg(unix)]
use std::sync::Arc;
use std::sync::{Mutex, MutexGuard, PoisonError};

use gstreamer::Element;
use papo_call::{CameraDevice, CameraDeviceId};

#[cfg(unix)]
pub(crate) use crate::camera_portal::CameraAccess;

/// Windows authorizes capture when a device is opened. The device
/// monitor can check for a camera before presenting a choice.
#[cfg(target_os = "windows")]
#[derive(Clone, Copy)]
pub(crate) enum CameraAccess {
    Granted,
    NoCamera,
    Declined,
}

/// Whether the camera can be opened now, or why not.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Readiness {
    /// It can: the synthetic camera, the portal's remote, or the system's own camera.
    Ready,
    /// Access must be asked for first (never asked, or the last answer may have changed: a
    /// camera plugged in, a choice changed in the system's settings).
    Ask,
    /// A request is on its way.
    Asking,
}

/// Why the camera can't be used, after asking.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[cfg_attr(windows, expect(dead_code, reason = "Windows has no camera portal"))]
pub(crate) enum Refusal {
    /// The person declined access.
    Declined,
    /// There is no camera.
    NoCamera,
    /// The portal failed, or there is no portal inside the sandbox.
    Unavailable,
}

/// The camera's source, shared by the engine and the shell.
pub(crate) struct CameraSource {
    state: Mutex<State>,
    /// Whether this build and run uses the synthetic camera.
    synthetic: bool,
    /// Whether Papo runs in a sandbox, where only the portal reaches a camera.
    #[cfg(unix)]
    sandboxed: bool,
}

struct State {
    access: Access,
    chosen: Option<CameraDeviceId>,
    /// Counts choices, the same camera chosen again included (`MediaDevices::camera_selection`).
    selection: u64,
}

#[derive(Clone)]
enum Access {
    NotAsked,
    Asking,
    /// The portal's remote; shared so a listing can use it off the lock.
    #[cfg(unix)]
    Granted(Arc<OwnedFd>),
    #[cfg(target_os = "windows")]
    Granted,
    #[cfg(target_os = "linux")]
    Loopback(Arc<Vec<crate::camera_loopback::Loopback>>),
    /// No Camera portal on this desktop.
    #[cfg(unix)]
    NoPortal,
    /// Declined, no camera, or unreachable: asked again on the next press.
    Refused,
}

impl CameraSource {
    /// Nothing asked yet; `chosen` is the camera saved on this device.
    pub(crate) fn new(chosen: Option<String>) -> CameraSource {
        CameraSource::with(chosen, synthetic_requested(), crate::sandbox::in_flatpak())
    }

    /// A source for tests: in a sandbox (only the portal reaches a camera), the synthetic camera
    /// standing in when `ready`.
    #[cfg(test)]
    pub(crate) fn for_test(ready: bool) -> CameraSource {
        CameraSource::with(None, ready, true)
    }

    fn with(chosen: Option<String>, synthetic: bool, sandboxed: bool) -> CameraSource {
        #[cfg(windows)]
        let _ = sandboxed;
        if synthetic {
            log::info!("calls use the synthetic camera (PAPO_SYNTHETIC_CAMERA=1)");
        }
        CameraSource {
            state: Mutex::new(State {
                access: Access::NotAsked,
                chosen: chosen.map(CameraDeviceId::from_stored),
                selection: 0,
            }),
            synthetic,
            #[cfg(unix)]
            sandboxed,
        }
    }

    /// Whether the camera can be opened now.
    pub(crate) fn readiness(&self) -> Readiness {
        if self.synthetic {
            return Readiness::Ready;
        }
        match self.lock().access {
            #[cfg(target_os = "windows")]
            Access::Granted => Readiness::Ready,
            #[cfg(unix)]
            Access::Granted(_) => Readiness::Ready,
            #[cfg(target_os = "linux")]
            Access::Loopback(_) => Readiness::Ready,
            #[cfg(unix)]
            Access::NoPortal if !self.sandboxed => Readiness::Ready,
            #[cfg(unix)]
            Access::NoPortal | Access::NotAsked | Access::Refused => Readiness::Ask,
            Access::Asking => Readiness::Asking,
            #[cfg(windows)]
            Access::NotAsked | Access::Refused => Readiness::Ask,
        }
    }

    /// A Windows privacy decision can change between presses. Check it
    /// again on an explicit action, without polling during device scans.
    pub(crate) fn on_press(&self) -> Readiness {
        let ready = self.readiness();
        #[cfg(windows)]
        if !self.synthetic && ready == Readiness::Ready {
            return Readiness::Ask;
        }
        ready
    }

    /// A request for access starts: returns whether this caller should make it (none is on its
    /// way and the camera isn't ready).
    pub(crate) fn begin_asking(&self) -> bool {
        if self.on_press() != Readiness::Ask {
            return false;
        }
        self.lock().access = Access::Asking;
        true
    }

    /// The portal answered: what the camera can do now.
    pub(crate) fn answered(&self, access: CameraAccess) -> Result<(), Refusal> {
        let (access, outcome) = match access {
            #[cfg(target_os = "windows")]
            CameraAccess::Granted => (Access::Granted, Ok(())),
            #[cfg(unix)]
            CameraAccess::Granted(remote) => (Access::Granted(Arc::new(remote)), Ok(())),
            #[cfg(target_os = "linux")]
            CameraAccess::Loopback(cameras) if !self.sandboxed => {
                (Access::Loopback(Arc::new(cameras)), Ok(()))
            }
            #[cfg(target_os = "linux")]
            CameraAccess::Loopback(_) => (Access::Refused, Err(Refusal::NoCamera)),
            #[cfg(unix)]
            CameraAccess::NoPortal if !self.sandboxed => (Access::NoPortal, Ok(())),
            #[cfg(unix)]
            CameraAccess::NoPortal | CameraAccess::Failed => {
                (Access::Refused, Err(Refusal::Unavailable))
            }
            CameraAccess::Declined => (Access::Refused, Err(Refusal::Declined)),
            CameraAccess::NoCamera => (Access::Refused, Err(Refusal::NoCamera)),
        };
        self.lock().access = access;
        outcome
    }

    /// Chooses camera `id`; none follows the default. An open camera reopens with it once the
    /// call hears the devices changed.
    pub(crate) fn choose(&self, id: Option<String>) {
        let mut state = self.lock();
        state.chosen = id.map(CameraDeviceId::from_stored);
        state.selection += 1;
    }

    /// Changes with each choice (`MediaDevices::camera_selection`).
    pub(crate) fn selection(&self) -> u64 {
        self.lock().selection
    }

    /// The cameras to choose from after access. Listing never asks for permission.
    /// Run off the UI thread because the device provider may block.
    #[cfg(unix)]
    pub(crate) fn list(&self) -> Option<Vec<CameraDevice>> {
        let access = self.lock().access.clone();
        match access {
            Access::Granted(remote) => Some(papo_call::list_cameras(remote.as_fd())),
            #[cfg(target_os = "linux")]
            Access::Loopback(_) => {
                let cameras = crate::camera_loopback::list();
                let listed = cameras.iter().map(|entry| entry.camera.clone()).collect();
                self.lock().access = Access::Loopback(Arc::new(cameras));
                Some(listed)
            }
            _ => None,
        }
    }

    #[cfg(target_os = "windows")]
    pub(crate) fn list(&self) -> Option<Vec<CameraDevice>> {
        (self.readiness() == Readiness::Ready).then(papo_call::list_cameras)
    }

    #[cfg(target_os = "windows")]
    pub(crate) fn open(&self) -> Option<Element> {
        #[cfg(feature = "synthetic-camera")]
        if self.synthetic {
            return papo_call::synthetic_camera();
        }
        let chosen = {
            let state = self.lock();
            if !matches!(state.access, Access::Granted) {
                return None;
            }
            state.chosen.clone()
        };
        papo_call::open_camera(chosen.as_ref())
    }

    #[cfg(unix)]
    /// A new, unopened source for the camera, if one can be had now.
    pub(crate) fn open(&self) -> Option<Element> {
        #[cfg(feature = "synthetic-camera")]
        if self.synthetic {
            return papo_call::synthetic_camera();
        }
        // The element is made off the lock: the first one may load GStreamer's registry, and the
        // interface thread takes the lock on every press.
        let (access, chosen) = {
            let state = self.lock();
            (state.access.clone(), state.chosen.clone())
        };
        match access {
            #[cfg(target_os = "linux")]
            Access::Granted(_) | Access::NoPortal
                if chosen
                    .as_ref()
                    .is_some_and(crate::camera_loopback::is_loopback) =>
            {
                None
            }
            Access::Granted(remote) => papo_call::open_camera(remote.as_fd(), chosen.as_ref()),
            #[cfg(target_os = "linux")]
            Access::Loopback(cameras) => crate::camera_loopback::open(&cameras, chosen.as_ref()),
            Access::NoPortal if !self.sandboxed => {
                papo_call::platform::system_camera(papo_sdk::CameraFacing::Front)
            }
            _ => None,
        }
    }

    fn lock(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// Whether this run asks for the synthetic camera: only a build with the `synthetic-camera`
/// feature can, and only with `PAPO_SYNTHETIC_CAMERA=1`.
fn synthetic_requested() -> bool {
    cfg!(feature = "synthetic-camera")
        && std::env::var_os("PAPO_SYNTHETIC_CAMERA").is_some_and(|value| value == "1")
}

#[cfg(test)]
#[cfg(unix)]
mod tests {
    use super::*;
    use std::os::unix::net::UnixStream;

    fn remote() -> OwnedFd {
        UnixStream::pair().unwrap().0.into()
    }

    #[test]
    fn nothing_opens_before_access_and_asking_starts_once() {
        let source = CameraSource::with(None, false, true);
        assert_eq!(source.readiness(), Readiness::Ask);
        assert!(source.open().is_none());
        assert!(source.list().is_none(), "listing never asks");
        assert!(source.begin_asking());
        assert!(!source.begin_asking(), "one request at a time");
        assert_eq!(source.readiness(), Readiness::Asking);
    }

    #[test]
    fn granted_the_camera_is_ready_and_a_refusal_says_why() {
        let source = CameraSource::with(None, false, true);
        source.begin_asking();
        assert_eq!(
            source.answered(CameraAccess::Declined),
            Err(Refusal::Declined)
        );
        // Asked again on the next press: the portal answers at once if nothing changed.
        assert_eq!(source.readiness(), Readiness::Ask);
        source.begin_asking();
        assert_eq!(source.answered(CameraAccess::Granted(remote())), Ok(()));
        assert_eq!(source.readiness(), Readiness::Ready);
    }

    #[test]
    fn without_a_portal_only_an_unsandboxed_papo_uses_the_system_camera() {
        let host = CameraSource::with(None, false, false);
        host.begin_asking();
        assert_eq!(host.answered(CameraAccess::NoPortal), Ok(()));
        assert_eq!(host.readiness(), Readiness::Ready);

        let sandboxed = CameraSource::with(None, false, true);
        sandboxed.begin_asking();
        assert_eq!(
            sandboxed.answered(CameraAccess::NoPortal),
            Err(Refusal::Unavailable)
        );
        assert!(sandboxed.open().is_none());
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn a_virtual_camera_cannot_open_in_flatpak_or_fall_back_to_another_camera() {
        let sandboxed = CameraSource::with(None, false, true);
        assert_eq!(
            sandboxed.answered(CameraAccess::Loopback(Vec::new())),
            Err(Refusal::NoCamera)
        );
        assert!(sandboxed.open().is_none());
        let host = CameraSource::with(Some("v4l2loopback:virtual:camera".into()), false, false);
        host.answered(CameraAccess::NoPortal).unwrap();
        assert!(host.open().is_none());
        host.answered(CameraAccess::Granted(remote())).unwrap();
        assert!(host.open().is_none());
    }

    #[test]
    fn the_synthetic_camera_needs_no_access() {
        let source = CameraSource::with(None, true, true);
        assert_eq!(source.readiness(), Readiness::Ready);
        assert!(!source.begin_asking());
    }
}
