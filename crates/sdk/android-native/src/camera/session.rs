//! The open cameras, by token: what a frame or a failure from the Kotlin host reaches. Each open
//! gets a new token, so a late frame of a camera already closed finds nothing and is dropped,
//! never pushed into the next one. A frame is repacked upright into a new buffer and pushed
//! into the source's `appsrc` (which drops its oldest when full); a failure posts the error that
//! makes the engine let the camera go.
//!
//! Owns the registry and the per-frame work; opening and closing are `source.rs`'s.

use super::{
    frames::{self, Rotation, Yuv420},
    host::{OpenFailure, Opened},
};
use gst::{glib, prelude::*};
use gstreamer as gst;
use gstreamer_app as gst_app;
use std::{
    collections::HashMap,
    sync::{
        Arc, LazyLock, Mutex, PoisonError,
        atomic::{AtomicBool, AtomicU64, Ordering},
    },
};

/// One open camera: where its frames go and how they are turned.
pub(crate) struct Session {
    token: u64,
    appsrc: gst_app::AppSrc,
    /// The source, to post a failure on; gone once the engine dropped it.
    element: glib::WeakRef<gst::Element>,
    /// The size the camera delivers, before turning.
    width: usize,
    height: usize,
    rotation: Rotation,
    /// Set by the first failure: one error is posted, later frames are dropped.
    failed: AtomicBool,
}

static SESSIONS: LazyLock<Mutex<Sessions>> = LazyLock::new(Mutex::default);

/// The open cameras, the tokens still opening, and a failure reported for one of those before
/// its session began.
#[derive(Default)]
struct Sessions {
    open: HashMap<u64, Arc<Session>>,
    opening: HashMap<u64, Option<OpenFailure>>,
}
static NEXT_TOKEN: AtomicU64 = AtomicU64::new(1);

/// A token no camera has had, opening from now until [`begin`] or [`end`].
pub(crate) fn next_token() -> u64 {
    let token = NEXT_TOKEN.fetch_add(1, Ordering::Relaxed);
    sessions().opening.insert(token, None);
    token
}

/// Makes `session` the one frames and failures for its token reach; the failure already
/// reported for its token if the camera was lost before it began.
pub(crate) fn begin(session: &Arc<Session>) -> Option<OpenFailure> {
    let mut sessions = sessions();
    if let Some(lost) = sessions.opening.remove(&session.token).flatten() {
        return Some(lost);
    }
    sessions.open.insert(session.token, Arc::clone(session));
    None
}

/// Frames and failures for `token` are dropped from now on.
pub(crate) fn end(token: u64) {
    let mut sessions = sessions();
    sessions.open.remove(&token);
    sessions.opening.remove(&token);
}

/// The open camera of `token`, if it is still open.
pub(crate) fn of(token: u64) -> Option<Arc<Session>> {
    sessions().open.get(&token).cloned()
}

/// `token`'s camera was lost: its session hears it, or, opening still, its [`begin`] will.
/// A token already ended has nothing left to tell.
pub(crate) fn lost(token: u64, failure: OpenFailure) {
    let open = {
        let mut sessions = sessions();
        if let Some(waiting) = sessions.opening.get_mut(&token) {
            waiting.get_or_insert(failure);
        }
        sessions.open.get(&token).map(Arc::clone)
    };
    // Posted outside the registry's lock.
    if let Some(open) = open {
        open.fail(failure);
    }
}

fn sessions() -> std::sync::MutexGuard<'static, Sessions> {
    SESSIONS.lock().unwrap_or_else(PoisonError::into_inner)
}

impl Session {
    pub(crate) fn new(
        token: u64,
        appsrc: gst_app::AppSrc,
        element: glib::WeakRef<gst::Element>,
        opened: &Opened,
    ) -> Arc<Self> {
        Arc::new(Self {
            token,
            appsrc,
            element,
            width: opened.width,
            height: opened.height,
            rotation: opened.rotation,
            failed: AtomicBool::new(false),
        })
    }

    pub(crate) const fn token(&self) -> u64 {
        self.token
    }

    /// Repacks `frame` upright and pushes it. A frame of another size than the camera was opened
    /// at, or with planes too short, is dropped.
    pub(crate) fn push(&self, frame: &Yuv420<'_>) {
        if self.failed.load(Ordering::Acquire) {
            return;
        }
        if (frame.width, frame.height) != (self.width, self.height) {
            return;
        }
        let (width, height) = self.rotation.turned(self.width, self.height);
        let Ok(mut buffer) = gst::Buffer::with_size(frames::i420_bytes(width, height)) else {
            return;
        };
        let written = buffer.get_mut().is_some_and(|buffer| {
            buffer
                .map_writable()
                .is_ok_and(|mut map| frames::write_i420(frame, self.rotation, &mut map) == Ok(()))
        });
        if written {
            // Flushing (stopping) refuses it; the next start takes new frames.
            let _ = self.appsrc.push_buffer(buffer);
        }
    }

    /// The camera was lost mid-call (taken by another app, disconnected, an error): posts it
    /// once, so the engine closes the camera and tells the call.
    pub(crate) fn fail(&self, failure: OpenFailure) {
        if self.failed.swap(true, Ordering::AcqRel) {
            return;
        }
        if let Some(element) = self.element.upgrade() {
            element.post_error_message(failure.message());
        }
    }
}
