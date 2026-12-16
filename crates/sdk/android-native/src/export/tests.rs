//! The exporter on files `GStreamer` writes here: probe, copy and encode checked by the same
//! rules the SDK verifies with. Each test is skipped (and says so) where the encoders that make
//! its fixture are not installed.

use super::*;
use gstreamer::prelude::*;
use papo_sdk::{EncodeSettings, ExportJob, FrameCap, FrameRate, VideoRate};

/// Runs a fixture pipeline that writes `path`; `None` when an element is missing or it fails.
fn written(description: &str, path: PathBuf) -> Option<PathBuf> {
    gstreamer::init().ok()?;
    let pipeline = gstreamer::parse::launch(description).ok()?;
    // Keep backslashes and spaces out of GStreamer's launch syntax.
    pipeline
        .downcast_ref::<gstreamer::Bin>()?
        .by_name("output")?
        .set_property("location", &path);
    pipeline.set_state(gstreamer::State::Playing).ok()?;
    let bus = pipeline.bus()?;
    let done = bus.timed_pop_filtered(
        gstreamer::ClockTime::from_seconds(60),
        &[gstreamer::MessageType::Eos, gstreamer::MessageType::Error],
    );
    let _ = pipeline.set_state(gstreamer::State::Null);
    matches!(done?.view(), gstreamer::MessageView::Eos(_)).then_some(path)
}

/// Ten seconds of 320×240 at 30 fps, a keyframe every second with B-frames, and AAC, in MP4
/// or Matroska; `None` where its encoders are missing.
fn fixture(directory: &Path, name: &str) -> Option<PathBuf> {
    gstreamer::init().ok()?;
    let aac = elements::aac_encoder(2)?;
    let matroska = Path::new(name)
        .extension()
        .is_some_and(|extension| extension.eq_ignore_ascii_case("mkv"));
    let muxer = if matroska { "matroskamux" } else { "mp4mux" };
    let path = directory.join(name);
    written(
        &format!(
            "videotestsrc num-buffers=300 pattern=ball ! \
             video/x-raw,width=320,height=240,framerate=30/1 ! \
             x264enc key-int-max=30 bframes=2 speed-preset=ultrafast ! h264parse ! \
             {muxer} name=mux ! filesink name=output \
             audiotestsrc num-buffers=469 samplesperbuffer=1024 ! audio/x-raw,rate=48000 ! \
             {aac} ! aacparse ! mux."
        ),
        path,
    )
}

/// Six seconds of VP8 and Opus in `WebM`: streams a muxer takes only by their own track.
fn webm(directory: &Path) -> Option<PathBuf> {
    let path = directory.join("source.webm");
    written(
        "videotestsrc num-buffers=150 ! video/x-raw,width=320,height=240,framerate=25/1 ! \
             vp8enc keyframe-max-dist=25 deadline=1 ! webmmux name=mux ! filesink name=output \
             audiotestsrc num-buffers=300 samplesperbuffer=960 ! audio/x-raw,rate=48000 ! \
             opusenc ! mux.",
        path,
    )
}

/// Six seconds of H.264 and uncompressed PCM in `QuickTime`: audio no decoder takes.
fn pcm_mov(directory: &Path) -> Option<PathBuf> {
    let path = directory.join("source.mov");
    written(
        "videotestsrc num-buffers=180 ! video/x-raw,width=320,height=240,framerate=30/1 ! \
             x264enc key-int-max=30 speed-preset=ultrafast ! h264parse ! qtmux name=mux ! \
             filesink name=output audiotestsrc num-buffers=282 samplesperbuffer=1024 ! \
             audio/x-raw,format=S16LE,rate=48000,channels=2 ! mux.",
        path,
    )
}

/// Runs `kind` over `source`'s `range` into a fresh output; returns the result and the output.
fn export(
    source: &Path,
    range: Option<TrimRange>,
    kind: ExportKind,
    max_bytes: u64,
    stop: &ExportStop,
) -> (Result<ExportedFile, ExportFailure>, tempfile::TempDir) {
    #[cfg(not(windows))]
    let directory = tempfile::tempdir().unwrap();
    // x264enc splits its statistics option at a drive-letter colon.
    // Give it a relative scratch path so both passes use this test's files.
    #[cfg(windows)]
    let directory = tempfile::tempdir_in(".").unwrap();
    #[cfg(windows)]
    let work = Path::new(directory.path().file_name().unwrap()).join("work");
    #[cfg(not(windows))]
    let work = directory.path().join("work");
    std::fs::create_dir(&work).unwrap();
    let output = directory.path().join("output");
    let job = ExportJob::new(source, &output, &work, range, kind, max_bytes);
    let result = GstExporter::default().export(&job, stop, &ExportProgress::unwatched());
    (result, directory)
}

macro_rules! or_skip {
    ($fixture:expr) => {
        match $fixture {
            Some(path) => path,
            None => {
                assert!(
                    std::env::var_os("PAPO_REQUIRE_MEDIA_FIXTURES").is_none(),
                    "required export fixture failed to build"
                );
                eprintln!("skipped: could not build the media fixture");
                return;
            }
        }
    };
}

macro_rules! fixture_or_skip {
    ($directory:expr, $name:expr) => {
        or_skip!(fixture($directory, $name))
    };
}

#[test]
fn a_probe_reads_length_streams_and_a_keyframe_a_second() {
    let directory = tempfile::tempdir().unwrap();
    let source = fixture_or_skip!(directory.path(), "source.mp4");
    let facts = GstExporter::default()
        .probe(&source, &ExportStop::never())
        .unwrap();
    assert!(
        facts.duration_us.abs_diff(10_000_000) < 100_000,
        "{}",
        facts.duration_us
    );
    let video = facts.video.unwrap();
    assert_eq!((video.display_width, video.display_height), (320, 240));
    assert_eq!(video.frame_rate, FrameRate::new(30, 1));
    assert_eq!(facts.audio.len(), 1);
    assert_eq!(facts.keyframes_us.len(), 10);
    assert!(
        facts
            .keyframes_us
            .windows(2)
            .all(|pair| { pair[1].abs_diff(pair[0]).abs_diff(1_000_000) < 1_000 })
    );
}

#[test]
fn a_copy_starts_at_its_keyframe_and_keeps_the_container() {
    let directory = tempfile::tempdir().unwrap();
    for name in ["source.mp4", "source.mkv"] {
        let source = fixture_or_skip!(directory.path(), name);
        let range = TrimRange {
            start_us: 3_000_000,
            end_us: 6_000_000,
        };
        let (result, output) = export(
            &source,
            Some(range),
            ExportKind::Remux,
            50_000_000,
            &ExportStop::never(),
        );
        let exported = result.unwrap();
        assert!(
            exported.duration_us.abs_diff(3_000_000) < 200_000,
            "{name}: {exported:?}"
        );
        assert!(exported.lead_us < 200_000, "{name}: {exported:?}");
        let written = output.path().join("output");
        let copy = probe::probe(&written, &ExportStop::never()).unwrap();
        assert_eq!(
            copy.format,
            probe::probe(&source, &ExportStop::never()).unwrap().format
        );
        // The cut keyframe is the copy's first frame, after its B-frame delay at most.
        assert!(
            copy.facts
                .keyframes_us
                .first()
                .is_some_and(|first| *first < 200_000),
            "{name}: {:?}",
            copy.facts.keyframes_us
        );
    }
}

#[test]
fn an_encode_holds_its_cap_and_size_and_leaves_no_statistics() {
    let directory = tempfile::tempdir().unwrap();
    let source = fixture_or_skip!(directory.path(), "source.mp4");
    let range = TrimRange {
        start_us: 2_500_000,
        end_us: 5_500_000,
    };
    let cap = FrameCap::new(FrameRate::new(15, 1).unwrap(), 50_000);
    for video in [
        VideoRate::Quality { crf: 30 },
        VideoRate::TwoPass { bps: 300_000 },
    ] {
        let settings = EncodeSettings::new(video, Some(120), 64_000).at_most(cap);
        let (result, output) = export(
            &source,
            Some(range),
            ExportKind::Encode(settings),
            50_000_000,
            &ExportStop::never(),
        );
        let exported = result.unwrap();
        assert!(
            exported.duration_us.abs_diff(3_000_000) < 100_000,
            "{exported:?}"
        );
        assert_eq!(exported.lead_us, 0);
        let written = probe::probe(&output.path().join("output"), &ExportStop::never()).unwrap();
        let shown = written.facts.video.unwrap();
        assert_eq!(shown.short_side(), 120);
        assert!(
            shown.frame_rate.unwrap().millihertz() <= 15_500,
            "{shown:?}"
        );
        assert_eq!(
            std::fs::read_dir(output.path().join("work"))
                .unwrap()
                .count(),
            0
        );
    }
}

#[test]
fn an_output_past_its_limit_stops_and_a_stop_is_heard() {
    let directory = tempfile::tempdir().unwrap();
    let source = fixture_or_skip!(directory.path(), "source.mp4");
    let (result, _output) = export(
        &source,
        None,
        ExportKind::Remux,
        10_000,
        &ExportStop::never(),
    );
    assert_eq!(result, Err(ExportFailure::OverLimit));
    let (stop, ask) = ExportStop::pair();
    ask();
    let settings = EncodeSettings::new(VideoRate::Quality { crf: 30 }, None, 64_000);
    let (result, output) = export(
        &source,
        None,
        ExportKind::Encode(settings),
        50_000_000,
        &stop,
    );
    assert_eq!(result, Err(ExportFailure::Stopped));
    assert_eq!(
        std::fs::read_dir(output.path().join("work"))
            .unwrap()
            .count(),
        0
    );
}

#[test]
fn what_is_not_a_container_here_is_unsupported() {
    let directory = tempfile::tempdir().unwrap();
    let source = directory.path().join("notes.txt");
    std::fs::write(&source, b"not media at all").unwrap();
    assert_eq!(
        GstExporter::default().probe(&source, &ExportStop::never()),
        Err(ExportFailure::Unsupported)
    );
}

#[test]
fn a_copy_of_vp8_and_opus_in_webm_keeps_both_on_their_own_tracks() {
    let directory = tempfile::tempdir().unwrap();
    let source = or_skip!(webm(directory.path()));
    let range = TrimRange {
        start_us: 2_000_000,
        end_us: 5_000_000,
    };
    let (result, output) = export(
        &source,
        Some(range),
        ExportKind::Remux,
        50_000_000,
        &ExportStop::never(),
    );
    let exported = result.unwrap();
    assert!(
        exported.duration_us.abs_diff(3_000_000) < 200_000,
        "{exported:?}"
    );
    let copy = probe::probe(&output.path().join("output"), &ExportStop::never()).unwrap();
    assert_eq!(copy.format, format::SourceFormat::Webm);
    assert!(copy.facts.video.is_some());
    assert_eq!(copy.facts.audio.len(), 1);
}

#[test]
fn an_encode_takes_uncompressed_audio_without_a_decoder() {
    let directory = tempfile::tempdir().unwrap();
    let source = or_skip!(pcm_mov(directory.path()));
    let settings = EncodeSettings::new(VideoRate::Quality { crf: 30 }, None, 64_000);
    let range = TrimRange {
        start_us: 1_000_000,
        end_us: 4_000_000,
    };
    let (result, output) = export(
        &source,
        Some(range),
        ExportKind::Encode(settings),
        50_000_000,
        &ExportStop::never(),
    );
    let exported = result.unwrap();
    assert!(
        exported.duration_us.abs_diff(3_000_000) < 100_000,
        "{exported:?}"
    );
    let encoded = probe::probe(&output.path().join("output"), &ExportStop::never()).unwrap();
    assert_eq!(encoded.facts.audio.len(), 1);
}

/// Six seconds of H.264 and six-channel AAC in MP4: 5.1 sound.
fn surround(directory: &Path) -> Option<PathBuf> {
    gstreamer::init().ok()?;
    let aac = elements::aac_encoder(6)?;
    let path = directory.join("surround.mp4");
    written(
        &format!(
            "videotestsrc num-buffers=180 ! video/x-raw,width=320,height=240,framerate=30/1 ! \
             x264enc key-int-max=30 speed-preset=ultrafast ! h264parse ! mp4mux name=mux ! \
             filesink name=output audiotestsrc num-buffers=282 samplesperbuffer=1024 ! \
             audio/x-raw,rate=48000,channels=6,channel-mask=(bitmask)0x3f ! {aac} ! aacparse ! \
             mux."
        ),
        path,
    )
}

#[test]
fn an_encode_keeps_every_channel_of_surround_sound() {
    let directory = tempfile::tempdir().unwrap();
    let source = or_skip!(surround(directory.path()));
    let settings = EncodeSettings::new(VideoRate::Quality { crf: 30 }, None, 256_000);
    let (result, output) = export(
        &source,
        None,
        ExportKind::Encode(settings),
        50_000_000,
        &ExportStop::never(),
    );
    result.unwrap();
    let encoded = probe::probe(&output.path().join("output"), &ExportStop::never()).unwrap();
    assert_eq!(encoded.facts.audio[0].channels, 6);
}
