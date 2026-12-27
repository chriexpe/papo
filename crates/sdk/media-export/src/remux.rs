//! A copy: every video, audio and subtitle stream of the kept part, through its parser, into
//! the source's own container with its index first, the file's tags kept. Each demuxed stream
//! is cut by a [`Cut::copy`] and shifted so the output begins at the cut keyframe's decode time.
//! Each goes to the muxer track of its kind, asked for by name. A video or audio stream the
//! container's muxer refuses fails the copy as unsupported; data tracks (a phone's sensors)
//! and subtitles it refuses are left out, as the desktop's copy leaves data tracks out.
//!
//! Owns the copy pipeline. The cut is `cut`'s; the limits and the run are `pipeline`'s.

use super::cut::{Cut, Window};
use super::elements::{self, BranchError};
use super::format::{self, SourceFormat};
use super::gate;
use super::pipeline::{self, ByteCeiling, Limits, Owned};
use super::probe::Probe;
use super::streams::StreamKind;
use gstreamer as gst;
use gstreamer::prelude::*;
use papo_sdk::{ExportFailure, ExportJob, ExportProgress, ExportStop};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

/// Writes `job`'s copy.
///
/// # Errors
/// The run's failures; [`ExportFailure::Unavailable`] without the elements;
/// [`ExportFailure::Unsupported`] for a stream its container can't carry.
pub(super) fn run(
    job: &ExportJob<'_>,
    probe: &Probe,
    window: Window,
    deadline: Duration,
    stop: &ExportStop,
    progress: &ExportProgress,
) -> Result<(), ExportFailure> {
    let pipeline = Owned::new();
    let bin = pipeline.get();
    let source = elements::element("filesrc")?;
    source.set_property(
        "location",
        job.source.to_str().ok_or(ExportFailure::Unsupported)?,
    );
    let demuxer = elements::element(probe.format.demuxer())?;
    let muxer = elements::element(probe.format.muxer())?;
    let sink = elements::element("filesink")?;
    sink.set_property(
        "location",
        job.output.to_str().ok_or(ExportFailure::Unsupported)?,
    );
    let end_ns = window
        .end_ns
        .unwrap_or_else(|| probe.running_ns(probe.facts.duration_us));
    let length_ns = end_ns.saturating_sub(window.keyframe_dts_ns);
    if probe.format.is_iso() {
        elements::reserve_index(&muxer, &probe.facts, length_ns);
    }
    bin.add_many([&source, &demuxer, &muxer, &sink])
        .map_err(|_| ExportFailure::Failed)?;
    source.link(&demuxer).map_err(|_| ExportFailure::Failed)?;
    muxer.link(&sink).map_err(|_| ExportFailure::Failed)?;
    let ceiling = ByteCeiling::watch(&sink, job.max_bytes)?;

    // Progress follows the first media stream linked.
    let reporting = AtomicBool::new(false);
    let weak = bin.downgrade();
    let progress = progress.clone();
    demuxer.connect_pad_added(move |_, pad| {
        let Some(bin) = weak.upgrade() else {
            return;
        };
        let caps = pad.current_caps();
        let kind = caps
            .as_ref()
            .map_or(StreamKind::Other, |caps| StreamKind::of(caps));
        let media = matches!(kind, StreamKind::Video(_) | StreamKind::Audio(_));
        let report = media && !reporting.swap(true, Ordering::Relaxed);
        let branch = Branch {
            bin: &bin,
            muxer: &muxer,
            window,
            progress: report.then_some((&progress, length_ns)),
        };
        if let Err(error) = branch.link(pad, kind, track(kind, caps.as_deref())) {
            elements::fail(&bin, &error);
        }
    });

    pipeline::run(
        &pipeline,
        &Limits {
            stop,
            deadline,
            scratch: Some((job.scratch, job.max_work_bytes)),
            over: Some(Arc::clone(&ceiling.over)),
        },
    )?;
    drop(pipeline);
    if probe.format == SourceFormat::M4a {
        format::brand_m4a(job.output).map_err(|error| ExportFailure::Io(error.kind()))?;
    }
    Ok(())
}

/// The muxer track template a stream of `kind` goes to; none for a data track.
fn track(kind: StreamKind, caps: Option<&gst::CapsRef>) -> Option<&'static str> {
    match kind {
        StreamKind::Video(_) => Some("video_%u"),
        StreamKind::Audio(_) => Some("audio_%u"),
        StreamKind::Other => {
            let text = caps
                .and_then(|caps| caps.structure(0))
                .is_some_and(|structure| {
                    let name = structure.name().as_str();
                    name.starts_with("text/") || name.starts_with("subtitle/")
                });
            text.then_some("subtitle_%u")
        }
    }
}

/// One demuxed stream's way into the muxer.
struct Branch<'a> {
    bin: &'a gst::Pipeline,
    muxer: &'a gst::Element,
    window: Window,
    /// Report progress from this stream, of this many nanoseconds.
    progress: Option<(&'a ExportProgress, u64)>,
}

impl Branch<'_> {
    /// Cuts `pad`'s stream and links it through a queue and its parser into the muxer's
    /// `track`; a stream left out is drained.
    fn link(
        &self,
        pad: &gst::Pad,
        kind: StreamKind,
        track: Option<&str>,
    ) -> Result<(), BranchError> {
        let media = matches!(kind, StreamKind::Video(_) | StreamKind::Audio(_));
        let requested = track.and_then(|track| self.muxer.request_pad_simple(track));
        let Some(requested) = requested else {
            if media {
                return Err(BranchError::Unsupported(
                    "the container takes no such stream",
                ));
            }
            return Ok(self.drain(pad)?);
        };
        let queue = elements::demuxed_queue()?;
        let mut chain = vec![queue.clone()];
        if let Some(name) = kind.parser() {
            chain.push(elements::make(name)?);
        }
        self.bin.add_many(&chain)?;
        gst::Element::link_many(&chain)?;
        let last = chain.last().ok_or_else(elements::missing_pad)?;
        let out = last.static_pad("src").ok_or_else(elements::missing_pad)?;
        if out.link(&requested).is_err() {
            self.muxer.release_request_pad(&requested);
            return Err(BranchError::Unsupported("the container refused the stream"));
        }
        for element in chain.iter().rev() {
            element.sync_state_with_parent()?;
        }

        let video = matches!(kind, StreamKind::Video(_));
        gate::attach(pad, Cut::copy(self.window, video));
        let queue_in = queue.static_pad("sink").ok_or_else(elements::missing_pad)?;
        if let Some((progress, length_ns)) = self.progress {
            pipeline::report_progress(
                &queue_in,
                self.window.keyframe_dts_ns,
                length_ns,
                progress,
                0,
                1,
            );
        }
        // The output begins at the cut keyframe's decode time.
        let shift = i64::try_from(self.window.keyframe_dts_ns).unwrap_or(i64::MAX);
        queue
            .static_pad("src")
            .ok_or_else(elements::missing_pad)?
            .set_offset(-shift);
        pad.link(&queue_in)
            .map(|_| ())
            .map_err(|_| gst::glib::bool_error!("a demuxed stream did not link").into())
    }

    /// A stream left out, drained until the range is past so the demuxer can stop.
    fn drain(&self, pad: &gst::Pad) -> Result<(), gst::glib::BoolError> {
        let sink = elements::drain()?;
        self.bin.add(&sink)?;
        sink.sync_state_with_parent()?;
        gate::attach(pad, Cut::drained(self.window));
        pad.link(&sink.static_pad("sink").ok_or_else(elements::missing_pad)?)
            .map(|_| ())
            .map_err(|_| gst::glib::bool_error!("a left-out stream did not link"))
    }
}
