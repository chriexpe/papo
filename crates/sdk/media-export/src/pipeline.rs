//! Running one `GStreamer` pipeline to its end for the exporter: watched about every 100 ms for
//! the SDK's stop, a deadline, the output's byte ceiling and the scratch directory's quota, and
//! always taken back to `Null` (its threads joined, its files closed) before the caller sees the
//! outcome.
//!
//! Owns the bus loop and the limits. Building the pipeline is the job's.

use gstreamer as gst;
use gstreamer::prelude::*;
use papo_sdk::{ExportFailure, ExportStop};
use std::io::ErrorKind;
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, Instant};

/// How often the loop looks at the stop, the deadline and the scratch directory.
const POLL: gst::ClockTime = gst::ClockTime::from_mseconds(100);

/// A pipeline that is taken back to `Null` when dropped, whatever ended its run.
pub(super) struct Owned(gst::Pipeline);

impl Owned {
    pub(super) fn new() -> Self {
        Self(gst::Pipeline::new())
    }

    pub(super) fn get(&self) -> &gst::Pipeline {
        &self.0
    }
}

impl Drop for Owned {
    fn drop(&mut self) {
        // Null joins the streaming threads and closes the files; its result says nothing more.
        let _ = self.0.set_state(gst::State::Null);
    }
}

/// What a run watches besides the bus.
pub(super) struct Limits<'a> {
    pub(super) stop: &'a ExportStop,
    /// The run fails with [`ExportFailure::TimedOut`] past this.
    pub(super) deadline: Duration,
    /// The scratch directory and the most bytes it may hold at once.
    pub(super) scratch: Option<(&'a Path, u64)>,
    /// Set by a [`ByteCeiling`] once the output passed its limit.
    pub(super) over: Option<Arc<AtomicBool>>,
}

/// Plays `pipeline` until its end of stream.
///
/// # Errors
/// [`ExportFailure::Stopped`], [`ExportFailure::TimedOut`], [`ExportFailure::OverLimit`],
/// [`ExportFailure::Io`] with [`ErrorKind::QuotaExceeded`] for the scratch quota, or the
/// pipeline's own error as [`failure`] maps it.
pub(super) fn run(pipeline: &Owned, limits: &Limits<'_>) -> Result<(), ExportFailure> {
    let pipeline = pipeline.get();
    let bus = pipeline.bus().ok_or(ExportFailure::Failed)?;
    if pipeline.set_state(gst::State::Playing).is_err() {
        return Err(first_error(&bus).unwrap_or(ExportFailure::Failed));
    }
    let started = Instant::now();
    loop {
        if limits.stop.is_stopped() {
            return Err(ExportFailure::Stopped);
        }
        if limits
            .over
            .as_ref()
            .is_some_and(|over| over.load(Ordering::Relaxed))
        {
            return Err(ExportFailure::OverLimit);
        }
        if started.elapsed() > limits.deadline {
            return Err(ExportFailure::TimedOut);
        }
        if let Some((directory, max_bytes)) = limits.scratch
            && directory_bytes(directory) > max_bytes
        {
            return Err(ExportFailure::Io(ErrorKind::QuotaExceeded));
        }
        let Some(message) = bus.timed_pop_filtered(
            POLL,
            &[
                gst::MessageType::Eos,
                gst::MessageType::Error,
                gst::MessageType::Warning,
            ],
        ) else {
            continue;
        };
        match message.view() {
            gst::MessageView::Eos(_) => break,
            gst::MessageView::Error(error) => return Err(failure(&error.error())),
            gst::MessageView::Warning(_) if loses_frames(&message) => {
                return Err(ExportFailure::Failed);
            }
            _ => {}
        }
    }
    // A pass that ended over its scratch quota was still over it.
    if let Some((directory, max_bytes)) = limits.scratch
        && directory_bytes(directory) > max_bytes
    {
        return Err(ExportFailure::Io(ErrorKind::QuotaExceeded));
    }
    // An end of stream after the ceiling was passed is still over it.
    if limits
        .over
        .as_ref()
        .is_some_and(|over| over.load(Ordering::Relaxed))
    {
        return Err(ExportFailure::OverLimit);
    }
    Ok(())
}

/// Whether a warning says that frames are missing from the output: Apple's encoder only warns
/// when the system takes it away, as from an app in the background, and goes on without what it
/// held.
fn loses_frames(warning: &gst::Message) -> bool {
    warning
        .src()
        .and_then(|source| source.downcast_ref::<gst::Element>())
        .and_then(gst::Element::factory)
        .is_some_and(|factory| factory.name().starts_with("vtenc_"))
}

/// The first error a pipeline that refused to start posted.
fn first_error(bus: &gst::Bus) -> Option<ExportFailure> {
    let message = bus.timed_pop_filtered(POLL, &[gst::MessageType::Error])?;
    match message.view() {
        gst::MessageView::Error(error) => Some(failure(&error.error())),
        _ => None,
    }
}

/// A pipeline error as the port's failure: media its elements don't take is unsupported, a full
/// disk or a failed read or write is I/O, anything else the tool's failure.
pub(super) fn failure(error: &gst::glib::Error) -> ExportFailure {
    if let Some(stream) = error.kind::<gst::StreamError>() {
        return match stream {
            gst::StreamError::TypeNotFound
            | gst::StreamError::WrongType
            | gst::StreamError::CodecNotFound
            | gst::StreamError::Demux
            | gst::StreamError::Format
            | gst::StreamError::NotImplemented => ExportFailure::Unsupported,
            _ => ExportFailure::Failed,
        };
    }
    if let Some(resource) = error.kind::<gst::ResourceError>() {
        return match resource {
            gst::ResourceError::NoSpaceLeft => ExportFailure::Io(ErrorKind::StorageFull),
            gst::ResourceError::NotFound => ExportFailure::Io(ErrorKind::NotFound),
            gst::ResourceError::Read
            | gst::ResourceError::Write
            | gst::ResourceError::OpenRead
            | gst::ResourceError::OpenWrite
            | gst::ResourceError::Seek => ExportFailure::Io(ErrorKind::Other),
            _ => ExportFailure::Failed,
        };
    }
    ExportFailure::Failed
}

/// The bytes the files directly in `directory` hold (a job's scratch has no subdirectories).
fn directory_bytes(directory: &Path) -> u64 {
    let Ok(entries) = std::fs::read_dir(directory) else {
        return 0;
    };
    entries
        .filter_map(Result::ok)
        .filter_map(|entry| entry.metadata().ok())
        .map(|metadata| metadata.len())
        .sum()
}

/// Holds a file sink to `max_bytes`: counts where its writes reach (a muxer seeks back to
/// rewrite its header, which is not new size) and drops everything past the limit, flagging it.
pub(super) struct ByteCeiling {
    pub(super) over: Arc<AtomicBool>,
}

impl ByteCeiling {
    /// Watches `sink`'s sink pad.
    pub(super) fn watch(sink: &gst::Element, max_bytes: u64) -> Result<Self, ExportFailure> {
        let pad = sink.static_pad("sink").ok_or(ExportFailure::Failed)?;
        let over = Arc::new(AtomicBool::new(false));
        let position = Arc::new(AtomicU64::new(0));
        let flagged = Arc::clone(&over);
        pad.add_probe(
            gst::PadProbeType::BUFFER | gst::PadProbeType::EVENT_DOWNSTREAM,
            move |_, info| {
                if let Some(gst::PadProbeData::Event(event)) = &info.data {
                    if let gst::EventView::Segment(segment) = event.view()
                        && let Some(segment) =
                            segment.segment().downcast_ref::<gst::format::Bytes>()
                    {
                        let start = segment.start().map_or(0, |start| *start);
                        position.store(start, Ordering::Relaxed);
                    }
                    return gst::PadProbeReturn::Ok;
                }
                let Some(buffer) = info.buffer() else {
                    return gst::PadProbeReturn::Ok;
                };
                let size = u64::try_from(buffer.size()).unwrap_or(u64::MAX);
                let reached = position
                    .fetch_add(size, Ordering::Relaxed)
                    .saturating_add(size);
                if reached > max_bytes {
                    flagged.store(true, Ordering::Relaxed);
                    return gst::PadProbeReturn::Drop;
                }
                gst::PadProbeReturn::Ok
            },
        )
        .ok_or(ExportFailure::Failed)?;
        Ok(Self { over })
    }
}

/// Reports a job's progress from the buffers leaving `pad`: how far past `from_ns` their running
/// time has come, of `length_ns`, as pass `pass` (from 0) of `passes`.
pub(super) fn report_progress(
    pad: &gst::Pad,
    from_ns: u64,
    length_ns: u64,
    progress: &papo_sdk::ExportProgress,
    pass: u64,
    passes: u64,
) {
    let progress = progress.clone();
    let segment: Arc<std::sync::Mutex<Option<gst::FormattedSegment<gst::ClockTime>>>> =
        Arc::default();
    pad.add_probe(
        gst::PadProbeType::BUFFER | gst::PadProbeType::EVENT_DOWNSTREAM,
        move |_, info| {
            let mut kept = segment
                .lock()
                .unwrap_or_else(std::sync::PoisonError::into_inner);
            match &info.data {
                Some(gst::PadProbeData::Event(event)) => {
                    if let gst::EventView::Segment(event) = event.view() {
                        *kept = event.segment().downcast_ref::<gst::ClockTime>().cloned();
                    }
                }
                Some(gst::PadProbeData::Buffer(buffer)) => {
                    let running = buffer.pts().and_then(|pts| match kept.as_ref() {
                        Some(segment) => segment.to_running_time(pts),
                        None => Some(pts),
                    });
                    if let Some(running) = running {
                        let done = running.nseconds().saturating_sub(from_ns).min(length_ns);
                        progress.report(
                            pass.saturating_mul(length_ns).saturating_add(done),
                            passes.saturating_mul(length_ns),
                        );
                    }
                }
                _ => {}
            }
            gst::PadProbeReturn::Ok
        },
    );
}
