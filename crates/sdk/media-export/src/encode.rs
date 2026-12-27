//! A re-encode: the video stream and every audio stream, decoded with `FFmpeg`'s decoders from
//! the keyframe before the range, kept exactly inside it (frames sooner than the cap allows
//! dropped, never duplicated; audio clipped to the sample), scaled to the shorter side asked
//! with square pixels, and written as H.264 High 8-bit 4:2:0 and AAC in MP4 with its index
//! first. With x264 a size goal runs two passes, the first writing only its statistics into
//! scratch; everything else is one pass.
//!
//! Owns the encode's passes and pipeline. Each stream's branch is `branches`'; the video
//! encoder is `encoder`'s; the cut is `cut`'s; the limits and the run are `pipeline`'s.

mod branches;
mod encoder;

use super::cut::Window;
use super::elements::{self, BranchError};
use super::pipeline::{self, ByteCeiling, Limits, Owned};
use super::probe::Probe;
use super::streams::StreamKind;
use branches::Branches;
use encoder::{Encoding, VideoEncoder};
use gstreamer::prelude::*;
use papo_sdk::{EncodeSettings, ExportFailure, ExportJob, ExportProgress, ExportStop};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

/// The x264 statistics base name in scratch; x264 adds `.mbtree` and temporary suffixes.
const STATS_NAME: &str = "x264-stats";

/// Whether an H.264 encoder is linked here.
pub(super) fn has_encoder() -> bool {
    VideoEncoder::available().is_some()
}

/// Writes `job`'s re-encode, in one pass or two.
///
/// # Errors
/// The run's failures; [`ExportFailure::Unsupported`] for a source without video or a scratch
/// path x264 can't be given; [`ExportFailure::Unavailable`] without the elements.
pub(super) fn run(
    job: &ExportJob<'_>,
    probe: &Probe,
    settings: EncodeSettings,
    window: Window,
    deadline: Duration,
    stop: &ExportStop,
    progress: &ExportProgress,
) -> Result<(), ExportFailure> {
    let video = probe.facts.video.ok_or(ExportFailure::Unsupported)?;
    let size = scaled_size(&video, settings.short_side);
    let encoder = VideoEncoder::available().ok_or(ExportFailure::Unavailable)?;
    let passes = encoder.passes(settings.video);
    let stats = Stats::new(job.scratch);
    // x264 takes its statistics path as text; one it can't take would land outside scratch.
    let stats_path = stats.base.to_str().ok_or(ExportFailure::Unsupported)?;
    let result = (0..passes).try_for_each(|number| {
        let pass = Pass {
            job,
            probe,
            branches: Branches {
                window,
                settings,
                video: Encoding {
                    encoder,
                    rate: settings.video,
                    source: video,
                    size,
                    frame_rate: settings.frame_rate.map(|cap| cap.rate),
                    stats: stats_path.to_owned(),
                },
                pass: number,
                passes,
                length_ns: length_ns(probe, window),
                progress: progress.clone(),
            },
        };
        pass.run(deadline, stop)
    });
    stats.remove();
    result
}

/// The kept part's length, in nanoseconds.
fn length_ns(probe: &Probe, window: Window) -> u64 {
    window
        .end_ns
        .unwrap_or_else(|| probe.running_ns(probe.facts.duration_us))
        .saturating_sub(window.start_ns)
}

/// x264's statistics files under scratch, removed whatever ends the job.
struct Stats {
    base: PathBuf,
}

impl Stats {
    fn new(scratch: &Path) -> Self {
        Self {
            base: scratch.join(STATS_NAME),
        }
    }

    fn remove(&self) {
        let Some(directory) = self.base.parent() else {
            return;
        };
        let Ok(entries) = std::fs::read_dir(directory) else {
            return;
        };
        for entry in entries.filter_map(Result::ok) {
            if entry.file_name().to_string_lossy().starts_with(STATS_NAME) {
                let _ = std::fs::remove_file(entry.path());
            }
        }
    }
}

/// The coded size to encode at: square pixels, the shorter side `short_side` (or the source's),
/// both even.
fn scaled_size(video: &papo_sdk::VideoFacts, short_side: Option<u32>) -> (u32, u32) {
    // The shown size before rotation: rotation stays a tag on the output.
    let (width, height) = if video.rotation_degrees % 180 == 90 {
        (video.display_height, video.display_width)
    } else {
        (video.display_width, video.display_height)
    };
    let shorter = width.min(height).max(1);
    let side = short_side.unwrap_or(shorter);
    let scale = |length: u32| {
        let scaled = u64::from(length) * u64::from(side) / u64::from(shorter);
        let even = scaled.div_ceil(2) * 2;
        u32::try_from(even.max(2)).unwrap_or(u32::MAX)
    };
    (scale(width), scale(height))
}

/// One pass of an encode.
struct Pass<'a> {
    job: &'a ExportJob<'a>,
    probe: &'a Probe,
    branches: Branches,
}

impl Pass<'_> {
    fn run(self, deadline: Duration, stop: &ExportStop) -> Result<(), ExportFailure> {
        let pipeline = Owned::new();
        let bin = pipeline.get();
        let source = elements::element("filesrc")?;
        source.set_property(
            "location",
            self.job.source.to_str().ok_or(ExportFailure::Unsupported)?,
        );
        let demuxer = elements::element(self.probe.format.demuxer())?;
        bin.add_many([&source, &demuxer])
            .map_err(|_| ExportFailure::Failed)?;
        source.link(&demuxer).map_err(|_| ExportFailure::Failed)?;
        let (end, over) = if self.branches.analysis() {
            let sink = elements::element("fakesink")?;
            sink.set_property("sync", false);
            bin.add(&sink).map_err(|_| ExportFailure::Failed)?;
            (sink, None)
        } else {
            let muxer = elements::element("mp4mux")?;
            elements::reserve_index(&muxer, &self.probe.facts, self.branches.length_ns);
            let sink = elements::element("filesink")?;
            sink.set_property(
                "location",
                self.job.output.to_str().ok_or(ExportFailure::Unsupported)?,
            );
            bin.add_many([&muxer, &sink])
                .map_err(|_| ExportFailure::Failed)?;
            muxer.link(&sink).map_err(|_| ExportFailure::Failed)?;
            let ceiling = ByteCeiling::watch(&sink, self.job.max_bytes)?;
            (muxer, Some(ceiling.over))
        };

        let weak = bin.downgrade();
        let video_taken = AtomicBool::new(false);
        let branches = self.branches;
        demuxer.connect_pad_added(move |_, pad| {
            let Some(bin) = weak.upgrade() else {
                return;
            };
            let kind = pad
                .current_caps()
                .map_or(StreamKind::Other, |caps| StreamKind::of(&caps));
            let taken = match kind {
                StreamKind::Video(_) if !video_taken.swap(true, Ordering::Relaxed) => {
                    branches.video(&bin, pad, &end)
                }
                StreamKind::Audio(_) if !branches.analysis() => branches.audio(&bin, pad, &end),
                _ => branches.discard(&bin, pad).map_err(BranchError::from),
            };
            if let Err(error) = taken {
                elements::fail(&bin, &error);
            }
        });

        pipeline::run(
            &pipeline,
            &Limits {
                stop,
                deadline,
                scratch: Some((self.job.scratch, self.job.max_work_bytes)),
                over,
            },
        )
    }
}

#[cfg(test)]
mod tests {
    //! The size an encode scales to.

    use super::*;
    use papo_sdk::{VideoCoding, VideoFacts};

    #[test]
    fn the_shorter_side_is_scaled_to_with_even_sides_and_rotation_left_as_a_tag() {
        let mut portrait = VideoFacts::new(VideoCoding::H264, 1920, 1080);
        (portrait.display_width, portrait.display_height) = (1080, 1920);
        portrait.rotation_degrees = 90;
        assert_eq!(scaled_size(&portrait, Some(720)), (1280, 720));
        let mut odd = VideoFacts::new(VideoCoding::H264, 853, 480);
        (odd.display_width, odd.display_height) = (853, 480);
        assert_eq!(scaled_size(&odd, None), (854, 480));
        assert_eq!(scaled_size(&odd, Some(360)), (640, 360));
    }
}
