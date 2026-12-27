//! The SDK's exporter port (`papo_sdk::MediaExporter`) over the `GStreamer` linked in this
//! image: probe, copy and re-encode in process, on the SDK's blocking worker, one export at a
//! time per client (the SDK's slot). Copies use the source's demuxer, parsers and muxer; encodes
//! decode with `FFmpeg`'s decoders and write H.264 (x264's, or Apple's) and AAC in MP4. Every output is checked
//! (`verify`) before the SDK sees it.
//!
//! Owns the port's implementation and the cut window. Planning what to ask for, scratch and
//! output paths, staging and verifying the result's metadata are the SDK's.

mod cut;
mod elements;
mod encode;
mod format;
mod gate;
mod pipeline;
mod probe;
mod remux;
mod streams;
mod verify;

use cut::Window;
use papo_sdk::{
    AudioCoding, ExportCapabilities, ExportFailure, ExportJob, ExportKind, ExportProgress,
    ExportStop, ExportedFile, MediaExporter, MediaFacts, TrimRange, VideoCoding,
};
use probe::Probe;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, PoisonError};
use std::time::Duration;

/// A job's deadline: this much, plus [`JOB_MICROS_PER_MEDIA_MICRO`] times the media it writes,
/// at most [`JOB_MOST`] (a phone encodes slower than a desktop; the desktop's own measure).
const JOB_BASE: Duration = Duration::from_mins(2);
const JOB_MICROS_PER_MEDIA_MICRO: u32 = 12;
const JOB_MOST: Duration = Duration::from_hours(4);

/// The elements every copy needs.
const COPY_ELEMENTS: [&str; 9] = [
    "filesrc",
    "filesink",
    "queue",
    "qtdemux",
    "matroskademux",
    "mp4mux",
    "qtmux",
    "matroskamux",
    "webmmux",
];

/// The elements an encode needs besides its encoders and decoders.
const ENCODE_ELEMENTS: [&str; 4] = [
    "videoconvert",
    "videoscale",
    "audioconvert",
    "audioresample",
];

/// `GStreamer` as the SDK's exporter. The last source probed is kept for that source's jobs
/// (staged sources are immutable and named by their digest: a kept probe is never stale).
#[derive(Default)]
pub struct GstExporter {
    last: Mutex<Option<(PathBuf, Probe)>>,
}

impl GstExporter {
    /// The source's probe: the one kept when it is the same file, else a new one.
    fn probed(&self, source: &Path, stop: &ExportStop) -> Result<Probe, ExportFailure> {
        let kept = self
            .last
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .as_ref()
            .filter(|(path, _)| path == source)
            .map(|(_, probe)| probe.clone());
        if let Some(probe) = kept {
            return Ok(probe);
        }
        let probe = probe::probe(source, stop)?;
        *self.last.lock().unwrap_or_else(PoisonError::into_inner) =
            Some((source.to_path_buf(), probe.clone()));
        Ok(probe)
    }
}

impl MediaExporter for GstExporter {
    fn capabilities(&self) -> ExportCapabilities {
        let present = |name: &&str| gstreamer::ElementFactory::find(name).is_some();
        let copy = COPY_ELEMENTS.iter().all(present);
        let encode = copy
            && ENCODE_ELEMENTS.iter().all(present)
            && encode::has_encoder()
            && elements::aac_encoder(2).is_some()
            && "video/x-h264, stream-format=avc, alignment=au"
                .parse::<gstreamer::Caps>()
                .is_ok_and(|caps| elements::decoder_for(&caps).is_some());
        ExportCapabilities::new(copy, encode)
    }

    fn probe(&self, source: &Path, stop: &ExportStop) -> Result<MediaFacts, ExportFailure> {
        self.probed(source, stop).map(|probe| probe.facts)
    }

    fn export(
        &self,
        job: &ExportJob<'_>,
        stop: &ExportStop,
        progress: &ExportProgress,
    ) -> Result<ExportedFile, ExportFailure> {
        let probe = self.probed(job.source, stop)?;
        let window = window(&probe, job.range)?;
        let deadline = deadline(&probe, job.range);
        match job.kind {
            ExportKind::Remux => {
                if probe.format == format::SourceFormat::Webm && !webm_carries(&probe.facts) {
                    // A `WebM` label on codecs `WebM` doesn't carry: its copy has nowhere to go.
                    return Err(ExportFailure::Unsupported);
                }
                remux::run(job, &probe, window, deadline, stop, progress)?;
            }
            ExportKind::Encode(settings) => {
                encode::run(job, &probe, settings, window, deadline, stop, progress)?;
            }
            _ => return Err(ExportFailure::Unsupported),
        }
        let checked = verify::output(job, &probe, stop)?;
        let lead_us = match job.kind {
            // A copy begins at its keyframe's decode time, its audio ahead of the first frame,
            // as read back.
            ExportKind::Remux => checked.lead_us,
            _ => 0,
        };
        Ok(ExportedFile::new(checked.facts.duration_us).leading(lead_us))
    }
}

/// Where a job's range lies in running time: from the keyframe at or before its start (the
/// first keyframe when none is), to its end.
fn window(probe: &Probe, range: Option<TrimRange>) -> Result<Window, ExportFailure> {
    if let Some(range) = range
        && range.end_us <= range.start_us
    {
        return Err(ExportFailure::Unsupported);
    }
    let start_ns = probe.running_ns(range.map_or(0, |range| range.start_us));
    let end_ns = range.map(|range| probe.running_ns(range.end_us));
    let keyframe = probe
        .keyframes_ns
        .iter()
        .rev()
        .find(|(presented, _)| *presented <= start_ns)
        .or_else(|| probe.keyframes_ns.first())
        .copied();
    let (keyframe_ns, keyframe_dts_ns) = match keyframe {
        Some(keyframe) => keyframe,
        // Audio only: every packet is a cut point.
        None => (start_ns, start_ns),
    };
    Ok(Window {
        keyframe_ns,
        keyframe_dts_ns: keyframe_dts_ns.min(keyframe_ns),
        start_ns,
        end_ns,
    })
}

fn deadline(probe: &Probe, range: Option<TrimRange>) -> Duration {
    let kept_us = range.map_or(probe.facts.duration_us, |range| {
        range.end_us.saturating_sub(range.start_us)
    });
    let media = Duration::from_micros(kept_us).saturating_mul(JOB_MICROS_PER_MEDIA_MICRO);
    (JOB_BASE + media).min(JOB_MOST)
}

/// Whether `WebM` can carry the source's streams (VP8, VP9 or AV1; Opus or Vorbis).
fn webm_carries(facts: &MediaFacts) -> bool {
    let video = facts.video.as_ref().is_none_or(|video| {
        matches!(
            video.codec,
            VideoCoding::Vp8 | VideoCoding::Vp9 | VideoCoding::Av1
        )
    });
    let audio = facts
        .audio
        .iter()
        .all(|audio| matches!(audio.codec, AudioCoding::Opus | AudioCoding::Vorbis));
    video && audio
}

#[cfg(test)]
mod tests;
