//! The phone's camera in calls (Christian chose Camera2, 2026-12-13): `papocamerasrc`, a
//! `GStreamer` source fed by the Kotlin host's Camera2 session, which papo-call opens as the
//! Android host's camera (`devices.rs`). Frames are repacked upright, so the call sends them as
//! the person sees them; a turn of the screen changes the camera selection, and the engine
//! reopens the camera upright once told (`FfiCall.devicesChanged`).
//!
//! Owns the camera selection. The element is `source.rs`'s, the open cameras `session.rs`'s,
//! the Kotlin host `host.rs`'s and the pixels `frames.rs`'s; Camera2 itself, its permission and
//! its thread are Kotlin's.

mod frames;
pub(crate) mod host;
mod session;
mod source;

pub(crate) use source::register;

use std::sync::atomic::{AtomicU64, Ordering};

/// Changes each time the screen turns: a camera open before is no longer upright.
static SELECTION: AtomicU64 = AtomicU64::new(0);

/// The camera selection now (`MediaDevices::camera_selection`).
pub(crate) fn selection() -> u64 {
    SELECTION.load(Ordering::Acquire)
}

/// The screen turned.
fn turned() {
    SELECTION.fetch_add(1, Ordering::AcqRel);
}

#[cfg(test)]
mod tests;
