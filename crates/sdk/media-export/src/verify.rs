//! Checking an export's output before the SDK sees it, by the SDK's rules
//! (`papo_sdk::export_check`): its facts read back by the same probe and compared with the
//! source's and the range; its packets as a player shows them (a time before its segment is one
//! an edit list hides) against the samples an MP4 stores, so a sample an edit list skips whole
//! is caught too; its size; and its first seconds decoding with no error tolerated.
//!
//! Owns reading the output for the check. The rules are the SDK's.

use super::cut::Cut;
use super::elements::{self, BranchError};
use super::format;
use super::gate;
use super::pipeline::{self, Limits, Owned};
use super::probe::{self, Probe};
use super::streams::StreamKind;
use gstreamer as gst;
use gstreamer::prelude::*;
use papo_sdk::export_check::{self, Mismatch, Slack};
use papo_sdk::{ExportFailure, ExportJob, ExportKind, ExportStop, MediaFacts};
use std::time::Duration;

/// How much of the output the decoding check reads, in nanoseconds (the desktop's three
/// seconds).
const DECODE_CHECK_NS: u64 = 3_000_000_000;

/// How long the decoding check may take.
const DECODE_DEADLINE: Duration = Duration::from_mins(1);

/// What the check read back from an output.
pub(super) struct Checked {
    pub(super) facts: MediaFacts,
    /// How long before its first video frame the output begins, in microseconds (a copy's
    /// audio lead).
    pub(super) lead_us: u64,
}

/// Checks `job`'s output against the source `probe` read.
///
/// # Errors
/// [`ExportFailure::OverLimit`] past the job's byte limit, [`ExportFailure::BadOutput`] when a
/// rule fails or its start doesn't decode, and the scans' own failures.
pub(super) fn output(
    job: &ExportJob<'_>,
    probe: &Probe,
    stop: &ExportStop,
) -> Result<Checked, ExportFailure> {
    let written = std::fs::metadata(job.output)
        .map_err(|error| ExportFailure::Io(error.kind()))?
        .len();
    if written > job.max_bytes {
        return Err(ExportFailure::OverLimit);
    }
    let (output, packets) = probe::shown(job.output, stop).map_err(unreadable)?;
    let bad = |mismatch: Mismatch| {
        log::warn!("an export's output failed its check: {mismatch:?}");
        ExportFailure::BadOutput
    };
    export_check::compare(&probe.facts, &output.facts, job.range).map_err(bad)?;
    if let ExportKind::Encode(settings) = job.kind {
        export_check::planned(&output.facts, &settings).map_err(bad)?;
    }
    // Matroska has no edit lists: what it stores is what a player is given.
    let stored = if output.format.is_iso() {
        format::stored_samples(job.output)
            .map_err(|error| ExportFailure::Io(error.kind()))?
            .ok_or(ExportFailure::BadOutput)?
    } else {
        packets.len() as u64
    };
    let stored = usize::try_from(stored).unwrap_or(usize::MAX);
    let lead_us =
        export_check::hidden(&packets, stored, Slack::for_source(&probe.facts)).map_err(bad)?;
    decodes(job.output, &output, stop)?;
    Ok(Checked {
        facts: output.facts,
        lead_us,
    })
}

/// An output the probe can't read back is a bad output, not an unsupported source.
fn unreadable(failure: ExportFailure) -> ExportFailure {
    match failure {
        ExportFailure::Unsupported | ExportFailure::Failed => ExportFailure::BadOutput,
        other => other,
    }
}

/// Decodes the output's first seconds of every stream, failing at the first error.
fn decodes(path: &std::path::Path, output: &Probe, stop: &ExportStop) -> Result<(), ExportFailure> {
    let pipeline = Owned::new();
    let bin = pipeline.get();
    let source = elements::element("filesrc")?;
    source.set_property("location", path.to_str().ok_or(ExportFailure::BadOutput)?);
    let demuxer = elements::element(output.format.demuxer())?;
    bin.add_many([&source, &demuxer])
        .map_err(|_| ExportFailure::Failed)?;
    source.link(&demuxer).map_err(|_| ExportFailure::Failed)?;
    let until_ns = output.origin_ns.saturating_add(DECODE_CHECK_NS);
    let weak = bin.downgrade();
    demuxer.connect_pad_added(move |_, pad| {
        let Some(bin) = weak.upgrade() else {
            return;
        };
        if let Err(error) = decode_branch(&bin, pad, until_ns) {
            elements::fail(&bin, &error);
        }
    });
    pipeline::run(
        &pipeline,
        &Limits {
            stop,
            deadline: DECODE_DEADLINE,
            scratch: None,
            over: None,
        },
    )
    .map_err(|failure| match failure {
        ExportFailure::Stopped | ExportFailure::TimedOut | ExportFailure::Io(_) => failure,
        _ => ExportFailure::BadOutput,
    })
}

/// demuxer → queue → parser → decoder (none for raw audio) → fake sink, ending the stream once
/// it passes `until_ns`. The decoder tolerates no error, as the desktop's `-xerror`.
fn decode_branch(bin: &gst::Pipeline, pad: &gst::Pad, until_ns: u64) -> Result<(), BranchError> {
    let caps = pad.current_caps().ok_or_else(elements::missing_pad)?;
    let kind = StreamKind::of(&caps);
    let mut chain = Vec::new();
    let media = matches!(kind, StreamKind::Video(_) | StreamKind::Audio(_));
    if media && !elements::raw_audio(&caps) {
        chain.push(gst::ElementFactory::make("queue").build()?);
        if let Some(name) = kind.parser() {
            chain.push(elements::make(name)?);
        }
        let decoder = elements::decoder_for(&caps)
            .ok_or(BranchError::Unsupported("no decoder"))?
            .create()
            .build()?;
        if decoder.has_property("max-errors") {
            decoder.set_property("max-errors", 0_i32);
        }
        chain.push(decoder);
    }
    chain.push(elements::drain()?);
    bin.add_many(&chain)?;
    gst::Element::link_many(&chain)?;
    for element in chain.iter().rev() {
        element.sync_state_with_parent()?;
    }
    let first = chain.first().ok_or_else(elements::missing_pad)?;
    gate::attach(pad, Cut::head(until_ns));
    pad.link(&first.static_pad("sink").ok_or_else(elements::missing_pad)?)
        .map(|_| ())
        .map_err(|_| gst::glib::bool_error!("a stream did not link").into())
}
