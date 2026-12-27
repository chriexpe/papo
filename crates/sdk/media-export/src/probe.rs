//! Reading a file's facts: its demuxer pushes every stream through its parser to a fake sink,
//! nothing decoded, and each buffer's running time, size and keyframe flag is measured on the
//! way. Keyframes come from the frame flags the container stores, on the same timeline as the
//! duration (from the first presented frame or sample).
//!
//! Owns the scan. Naming caps is `streams`'; the check of an export's output reads the same
//! scan with its packets kept.

use super::elements;
use super::format::SourceFormat;
use super::pipeline::{self, Limits, Owned};
use super::streams::{self, Measured, StreamKind};
use gstreamer as gst;
use gstreamer::prelude::*;
use papo_sdk::export_check::ShownPacket;
use papo_sdk::{ExportFailure, ExportStop, MAX_KEYFRAMES, MediaFacts};
use std::path::Path;
use std::sync::{Arc, Mutex, PoisonError};
use std::time::Duration;

/// How long a scan may take: reading a large file from flash, nothing decoded.
const SCAN_DEADLINE: Duration = Duration::from_mins(2);

/// The most frame times kept for the spacing of a video stream (a day at 24 fps).
const MAX_FRAME_TIMES: usize = 2_100_000;

/// A source's facts with what its jobs need to cut it.
#[derive(Clone, Debug)]
pub(super) struct Probe {
    pub(super) facts: MediaFacts,
    pub(super) format: SourceFormat,
    /// The running time the facts' zero sits at, in nanoseconds.
    pub(super) origin_ns: u64,
    /// The video's keyframes as `(presentation, decode)` running times in nanoseconds,
    /// ascending: where a copy can start, and where its output then begins.
    pub(super) keyframes_ns: Arc<[(u64, u64)]>,
}

impl Probe {
    /// A time on the facts' timeline, in microseconds, as running time in nanoseconds.
    pub(super) fn running_ns(&self, facts_us: u64) -> u64 {
        self.origin_ns
            .saturating_add(facts_us.saturating_mul(1_000))
    }
}

/// Every buffer a scan saw, as `(video, signed running time in nanoseconds)`: negative
/// before its segment's start, where an edit list hides it; none when untimed.
type Packets = Arc<Mutex<Vec<(bool, Option<i64>)>>>;

/// One stream as the scan saw it.
#[derive(Default)]
struct Stream {
    kind: Option<StreamKind>,
    caps: Option<gst::Caps>,
    rotation_degrees: u16,
    measured: Measured,
    /// Presentation times of every frame (video), in nanoseconds, for its spacing.
    frame_times: Vec<u64>,
    /// Keyframe `(presentation, decode)` times (video), in nanoseconds.
    keyframes: Vec<(u64, u64)>,
    too_many_keyframes: bool,
    segment: Option<gst::FormattedSegment<gst::ClockTime>>,
}

/// What a scan read, before it becomes facts.
struct Scan {
    streams: Vec<Stream>,
    /// Every buffer, as `(video, running time or None before the segment)`, when kept.
    packets: Option<Vec<(bool, Option<i64>)>>,
}

/// Reads `source`'s facts.
///
/// # Errors
/// [`ExportFailure::Unsupported`] for a container this exporter doesn't read, a file without
/// video or audio, or more than [`MAX_KEYFRAMES`] keyframes; the scan's own failures otherwise.
pub(super) fn probe(source: &Path, stop: &ExportStop) -> Result<Probe, ExportFailure> {
    let format = SourceFormat::of(source).ok_or(ExportFailure::Unsupported)?;
    let size_bytes = std::fs::metadata(source)
        .map_err(|error| ExportFailure::Io(error.kind()))?
        .len();
    let scan = scan(source, format, stop, false)?;
    facts(&scan, format, size_bytes)
}

/// An output's facts and its packets as a player shows them, for its check.
pub(super) fn shown(
    output: &Path,
    stop: &ExportStop,
) -> Result<(Probe, Vec<ShownPacket>), ExportFailure> {
    let format = SourceFormat::of(output).ok_or(ExportFailure::Unsupported)?;
    let size_bytes = std::fs::metadata(output)
        .map_err(|error| ExportFailure::Io(error.kind()))?
        .len();
    let scan = scan(output, format, stop, true)?;
    let probe = facts(&scan, format, size_bytes)?;
    let origin_ns = probe.origin_ns;
    let packets = scan
        .packets
        .unwrap_or_default()
        .into_iter()
        .map(|(video, running_ns)| match running_ns {
            Some(running_ns) => {
                let micros = (i128::from(running_ns) - i128::from(origin_ns)) / 1_000;
                let micros = i64::try_from(micros).unwrap_or(i64::MAX);
                ShownPacket::new(video, micros, false)
            }
            // Untimed: nothing places it, so a player never shows it.
            None => ShownPacket::new(video, 0, true),
        })
        .collect();
    Ok((probe, packets))
}

/// The facts a scan read, with the running times jobs cut on.
fn facts(scan: &Scan, format: SourceFormat, size_bytes: u64) -> Result<Probe, ExportFailure> {
    let kept = |stream: &&Stream| {
        matches!(
            stream.kind,
            Some(StreamKind::Video(_) | StreamKind::Audio(_))
        ) && stream.measured.frames > 0
    };
    let origin_ns = scan
        .streams
        .iter()
        .filter(kept)
        .filter_map(|stream| stream.measured.first_ns)
        .min()
        .ok_or(ExportFailure::Unsupported)?;
    let end_ns = scan
        .streams
        .iter()
        .filter(kept)
        .filter_map(|stream| stream.measured.end_ns)
        .max()
        .unwrap_or(origin_ns);
    let duration_us = end_ns.saturating_sub(origin_ns) / 1_000;
    if duration_us == 0 {
        return Err(ExportFailure::Unsupported);
    }
    let mut facts = MediaFacts::new(format.container(), duration_us, size_bytes);
    let mut other_streams: u16 = 0;
    let mut keyframes_ns: Arc<[(u64, u64)]> = Arc::from([]);
    for stream in &scan.streams {
        let caps = stream.caps.as_ref();
        match (stream.kind, caps) {
            (Some(StreamKind::Video(coding)), Some(caps)) if facts.video.is_none() => {
                if stream.too_many_keyframes {
                    return Err(ExportFailure::Unsupported);
                }
                facts.video = Some(streams::video_facts(
                    coding,
                    caps,
                    stream.rotation_degrees,
                    &stream.measured,
                ));
                let mut keyframes = stream.keyframes.clone();
                keyframes.sort_unstable();
                keyframes.dedup_by_key(|(presented, _)| *presented);
                let mut presented_us: Vec<u64> = keyframes
                    .iter()
                    .map(|(presented, _)| presented.saturating_sub(origin_ns) / 1_000)
                    .collect();
                presented_us.dedup();
                facts.keyframes_us = Arc::from(presented_us);
                keyframes_ns = Arc::from(keyframes);
            }
            (Some(StreamKind::Audio(coding)), Some(caps)) => {
                facts
                    .audio
                    .push(streams::audio_facts(coding, caps, &stream.measured));
            }
            _ => other_streams = other_streams.saturating_add(1),
        }
    }
    facts.other_streams = other_streams;
    if facts.video.is_none() && facts.audio.is_empty() {
        return Err(ExportFailure::Unsupported);
    }
    Ok(Probe {
        facts,
        format,
        origin_ns,
        keyframes_ns,
    })
}

/// Runs the scan pipeline over `path`.
fn scan(
    path: &Path,
    format: SourceFormat,
    stop: &ExportStop,
    keep_packets: bool,
) -> Result<Scan, ExportFailure> {
    let pipeline = Owned::new();
    let source = gst::ElementFactory::make("filesrc")
        .property("location", path.to_str().ok_or(ExportFailure::Unsupported)?)
        .build()
        .map_err(|_| ExportFailure::Unavailable)?;
    let demuxer = gst::ElementFactory::make(format.demuxer())
        .build()
        .map_err(|_| ExportFailure::Unavailable)?;
    pipeline
        .get()
        .add_many([&source, &demuxer])
        .map_err(|_| ExportFailure::Failed)?;
    source.link(&demuxer).map_err(|_| ExportFailure::Failed)?;

    let streams: Arc<Mutex<Vec<Stream>>> = Arc::default();
    let packets: Option<Packets> = keep_packets.then(Arc::default);
    let bin = pipeline.get().downgrade();
    let seen = Arc::clone(&streams);
    let kept = packets.clone();
    demuxer.connect_pad_added(move |_, pad| {
        let Some(bin) = bin.upgrade() else {
            return;
        };
        let index = {
            let mut streams = seen.lock().unwrap_or_else(PoisonError::into_inner);
            streams.push(Stream::default());
            streams.len() - 1
        };
        let kind = pad
            .current_caps()
            .map_or(StreamKind::Other, |caps| StreamKind::of(&caps));
        if let Err(error) = attach(&bin, pad, kind, index, &seen, kept.clone()) {
            log::debug!("a probe could not read one stream: {error}");
        }
    });

    pipeline::run(
        &pipeline,
        &Limits {
            stop,
            deadline: SCAN_DEADLINE,
            scratch: None,
            over: None,
        },
    )?;
    drop(pipeline);
    let streams = std::mem::take(&mut *streams.lock().unwrap_or_else(PoisonError::into_inner));
    let packets = packets.map(|packets| {
        std::mem::take(&mut *packets.lock().unwrap_or_else(PoisonError::into_inner))
    });
    let mut streams = streams;
    for stream in &mut streams {
        spacing(stream);
    }
    Ok(Scan { streams, packets })
}

/// Links `pad` through its parser (when one is registered) to a fake sink, measuring on the
/// way out.
fn attach(
    bin: &gst::Pipeline,
    pad: &gst::Pad,
    kind: StreamKind,
    index: usize,
    streams: &Arc<Mutex<Vec<Stream>>>,
    packets: Option<Packets>,
) -> Result<(), gst::glib::BoolError> {
    let sink = gst::ElementFactory::make("fakesink")
        .property("sync", false)
        .property("async", false)
        .build()?;
    bin.add(&sink)?;
    let measured_pad = if let Some(name) = kind.parser() {
        let parser = gst::ElementFactory::make(name).build()?;
        bin.add(&parser)?;
        parser.link(&sink)?;
        parser.sync_state_with_parent()?;
        pad.link(
            &parser
                .static_pad("sink")
                .ok_or_else(elements::missing_pad)?,
        )
        .map_err(|_| elements::missing_pad())?;
        parser.static_pad("src").ok_or_else(elements::missing_pad)?
    } else {
        pad.link(&sink.static_pad("sink").ok_or_else(elements::missing_pad)?)
            .map_err(|_| elements::missing_pad())?;
        pad.clone()
    };
    sink.sync_state_with_parent()?;
    let streams = Arc::clone(streams);
    let video = matches!(kind, StreamKind::Video(_));
    measured_pad.add_probe(
        gst::PadProbeType::BUFFER | gst::PadProbeType::EVENT_DOWNSTREAM,
        move |_, info| {
            let mut streams = streams.lock().unwrap_or_else(PoisonError::into_inner);
            let Some(stream) = streams.get_mut(index) else {
                return gst::PadProbeReturn::Ok;
            };
            match &info.data {
                Some(gst::PadProbeData::Event(event)) => read_event(stream, kind, event),
                Some(gst::PadProbeData::Buffer(buffer)) => {
                    let running_ns = signed_running(stream, buffer);
                    if running_ns.is_some_and(|running_ns| running_ns >= 0) {
                        // An untimed buffer measures nothing.
                        let _ = measure(stream, video, buffer);
                    }
                    if let Some(packets) = &packets {
                        packets
                            .lock()
                            .unwrap_or_else(PoisonError::into_inner)
                            .push((video, running_ns));
                    }
                }
                _ => {}
            }
            gst::PadProbeReturn::Ok
        },
    );
    Ok(())
}

/// Keeps what a stream's caps, segment and tag events say.
fn read_event(stream: &mut Stream, kind: StreamKind, event: &gst::Event) {
    match event.view() {
        gst::EventView::Caps(caps) => {
            let caps = caps.caps_owned();
            // The parser's caps can settle a codec the demuxer named only broadly.
            stream.kind = Some(match StreamKind::of(&caps) {
                StreamKind::Other => kind,
                settled => settled,
            });
            stream.caps = Some(caps);
        }
        gst::EventView::Segment(segment) => {
            stream.segment = segment.segment().downcast_ref::<gst::ClockTime>().cloned();
        }
        gst::EventView::Tag(tag) => {
            if let Some(orientation) = tag.tag().get::<gst::tags::ImageOrientation>() {
                stream.rotation_degrees = streams::rotation(orientation.get());
            }
        }
        _ => {}
    }
}

/// A buffer's running time in nanoseconds, signed: negative before its segment's start.
fn signed_running(stream: &Stream, buffer: &gst::BufferRef) -> Option<i64> {
    let pts = buffer.pts()?;
    let Some(segment) = &stream.segment else {
        return i64::try_from(pts.nseconds()).ok();
    };
    match segment.to_running_time_full(pts)? {
        gst::Signed::Positive(running) => i64::try_from(running.nseconds()).ok(),
        gst::Signed::Negative(before) => i64::try_from(before.nseconds()).ok().map(|ns| -ns),
    }
}

/// Measures one buffer shown (inside its segment).
fn measure(stream: &mut Stream, video: bool, buffer: &gst::BufferRef) -> Option<()> {
    let pts = buffer.pts()?;
    let running = match &stream.segment {
        Some(segment) => segment.to_running_time(pts)?.nseconds(),
        None => pts.nseconds(),
    };
    let measured = &mut stream.measured;
    measured.frames = measured.frames.saturating_add(1);
    measured.bytes = measured
        .bytes
        .saturating_add(u64::try_from(buffer.size()).unwrap_or(u64::MAX));
    measured.first_ns = Some(
        measured
            .first_ns
            .map_or(running, |first| first.min(running)),
    );
    let end = running.saturating_add(buffer.duration().map_or(0, gst::ClockTime::nseconds));
    measured.end_ns = Some(measured.end_ns.map_or(end, |last| last.max(end)));
    if video {
        if stream.frame_times.len() < MAX_FRAME_TIMES {
            stream.frame_times.push(running);
        }
        if !buffer.flags().contains(gst::BufferFlags::DELTA_UNIT) {
            let decoded = match (&stream.segment, buffer.dts()) {
                (Some(segment), Some(dts)) => {
                    segment.to_running_time(dts).map(gst::ClockTime::nseconds)
                }
                (None, Some(dts)) => Some(dts.nseconds()),
                _ => None,
            }
            .unwrap_or(running);
            if stream.keyframes.len() < MAX_KEYFRAMES {
                stream.keyframes.push((running, decoded));
            } else {
                stream.too_many_keyframes = true;
            }
        }
    }
    Some(())
}

/// The shortest and longest gap between a video stream's frames in presentation order.
fn spacing(stream: &mut Stream) {
    let mut times = std::mem::take(&mut stream.frame_times);
    times.sort_unstable();
    for pair in times.windows(2) {
        let gap = pair[1] - pair[0];
        if gap == 0 {
            continue;
        }
        let measured = &mut stream.measured;
        measured.shortest_gap_ns = Some(measured.shortest_gap_ns.map_or(gap, |gap0| gap0.min(gap)));
        measured.longest_gap_ns = Some(measured.longest_gap_ns.map_or(gap, |gap0| gap0.max(gap)));
    }
}
