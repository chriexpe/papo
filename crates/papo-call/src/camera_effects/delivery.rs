//! Reject pictures still queued when a selection or camera changes. The send line consumes
//! its ticket before scaling and encoding. A queued picture must never keep a camera alive.

use gst::{glib, meta::CustomMeta, prelude::*};
use gstreamer as gst;
use papo_sdk::{CameraBackground, CameraEffectCapture};
use std::sync::{Arc, Once, Weak};

const META: &str = "PapoCameraFrameMeta";

#[derive(Clone, glib::Boxed)]
#[boxed_type(name = "PapoCameraFrameTicket")]
struct Ticket {
    capture: Weak<CameraEffectCapture>,
    revision: u64,
}

pub(super) fn register() {
    static REGISTER: Once = Once::new();
    REGISTER.call_once(|| CustomMeta::register(META, &[]));
}

pub(super) fn mark(
    buffer: &mut gst::BufferRef,
    capture: &Arc<CameraEffectCapture>,
    revision: u64,
) -> bool {
    let Ok(mut meta) = CustomMeta::add(buffer, META) else {
        return false;
    };
    let ticket = Ticket {
        capture: Arc::downgrade(capture),
        revision,
    };
    meta.mut_structure().set("ticket", ticket);
    true
}

fn current(meta: &CustomMeta) -> bool {
    meta.structure()
        .get::<Ticket>("ticket")
        .is_ok_and(|ticket| {
            ticket
                .capture
                .upgrade()
                .is_some_and(|capture| capture.accepts(ticket.revision))
        })
}

fn off(capture: &CameraEffectCapture) -> Option<u64> {
    let state = capture.current()?;
    matches!(state.background, CameraBackground::Off).then_some(state.revision())
}

/// With effects off the tee passes the exact original, even when its header is shared.
/// Attach the ticket only when the existing appsrc handoff already restamps the buffer.
pub(crate) fn handoff(buffer: &mut gst::BufferRef, capture: &Arc<CameraEffectCapture>) -> bool {
    if let Ok(meta) = CustomMeta::from_buffer(buffer, META) {
        return current(&meta);
    }
    off(capture).is_some_and(|revision| mark(buffer, capture, revision))
}

pub(crate) fn preview(buffer: &gst::BufferRef, capture: &CameraEffectCapture) -> bool {
    match CustomMeta::from_buffer(buffer, META) {
        Ok(meta) => current(&meta),
        Err(_) => off(capture).is_some(),
    }
}

pub(crate) fn guard(queue: &gst::Element) -> Result<(), ()> {
    queue
        .static_pad("src")
        .ok_or(())?
        .add_probe(
            gst::PadProbeType::BUFFER | gst::PadProbeType::BUFFER_LIST,
            |_, info| {
                if info.buffer().is_some_and(|buffer| {
                    CustomMeta::from_buffer(buffer, META).is_ok_and(|meta| current(&meta))
                }) {
                    gst::PadProbeReturn::Ok
                } else {
                    gst::PadProbeReturn::Drop
                }
            },
        )
        .ok_or(())?;
    Ok(())
}
