//! Timestamped, paced sources through the production capture graph. Measure the tee before
//! either consumer, including rate conversion, without encoder and display scheduling noise.

use super::*;
use crate::camera_capture::CameraCapture;
use gst::meta::ReferenceTimestampMeta;
use std::sync::atomic::AtomicBool;

static RECORD: AtomicBool = AtomicBool::new(false);
static STATS: Mutex<Stats> = Mutex::new(Stats::new());

struct Stats {
    processing_us: Vec<u128>,
    shared: usize,
    copies: usize,
    composites: usize,
}

impl Stats {
    const fn new() -> Self {
        Self {
            processing_us: Vec::new(),
            shared: 0,
            copies: 0,
            composites: 0,
        }
    }
}

pub(in crate::camera_effects) fn start(buffer: &gst::Buffer) -> Option<(Instant, usize)> {
    if !RECORD.load(Ordering::Relaxed) {
        return None;
    }
    if !buffer.is_writable() || !buffer.is_all_memory_writable() {
        STATS.lock().unwrap().shared += 1;
    }
    Some((Instant::now(), buffer.peek_memory(0).as_ptr() as usize))
}

pub(in crate::camera_effects) fn finish(
    sample: Option<(Instant, usize)>,
    buffer: &gst::Buffer,
    ok: bool,
) {
    if let Some((start, memory)) = sample {
        let elapsed_us = start.elapsed().as_micros();
        let mut stats = STATS.lock().unwrap();
        stats.processing_us.push(elapsed_us);
        stats.copies += usize::from(memory != buffer.peek_memory(0).as_ptr() as usize);
        stats.composites += usize::from(ok);
    }
}

#[test]
#[ignore = "paced capture benchmark, run in isolation"]
fn camera_cadence() {
    let _guard = BENCHMARK.lock().unwrap();
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    let fps: u64 = std::env::var("PAPO_FPS")
        .unwrap_or("5".into())
        .parse()
        .unwrap();
    let color = std::env::var("PAPO_COLOR").unwrap_or("bt601".into());
    let effect = match std::env::var("PAPO_EFFECT").as_deref() {
        Ok("off") => CameraBackground::Off,
        Ok("image") => CameraBackground::Hills,
        Ok("switch") => large_photo(),
        _ => CameraBackground::Blur(70),
    };
    let enabled = !matches!(effect, CameraBackground::Off);
    let switches = matches!(effect, CameraBackground::Custom(_));
    select(&client, effect.clone());
    assert!((1..=120).contains(&fps));
    let advertised = fps.max(30);
    // Advertise 720p30 like a camera that slows down in low light. Advance the actual
    // timestamps and buffer durations at the requested source rate.
    let bin = gst::parse::bin_from_description(&format!(
        "appsrc name=source is-live=true format=time ! capsfilter caps=video/x-raw,format=NV12,width=1280,height=720,framerate={advertised}/1,colorimetry={color}"
    ), true).unwrap();
    let src = bin.by_name("source").unwrap().downcast::<AppSrc>().unwrap();
    let capture = CameraCapture::open(bin.upcast(), "NV12", effects.open(), None).unwrap();
    assert_eq!(capture.size().width_px, 1280);
    let element = |name: &str, drop_only: bool| {
        capture.graph().children().into_iter().find(|e| {
            e.factory().is_some_and(|f| f.name() == name)
                && (name != "videorate" || e.property::<bool>("drop-only") == drop_only)
        })
    };
    let rate = element("videorate", false).unwrap();
    let limit = element("videorate", true);
    let (tx, rx) = std::sync::mpsc::channel();
    let start = Instant::now();
    element("tee", false)
        .unwrap()
        .static_pad("sink")
        .unwrap()
        .add_probe(
            gst::PadProbeType::BUFFER | gst::PadProbeType::EVENT_DOWNSTREAM,
            move |_, info| {
                if let Some(buffer) = info.buffer() {
                    let stamp = buffer
                        .meta::<ReferenceTimestampMeta>()
                        .map(|meta| meta.timestamp());
                    tx.send(Some((stamp, buffer.pts().unwrap(), start.elapsed())))
                        .unwrap();
                } else if info
                    .event()
                    .is_some_and(|e| e.type_() == gst::EventType::Eos)
                {
                    tx.send(None).unwrap();
                }
                gst::PadProbeReturn::Ok
            },
        )
        .unwrap();
    let reference = gst::Caps::new_empty_simple("timestamp/x-papo");
    *STATS.lock().unwrap() = Stats::new();
    INFERENCES.store(0, Ordering::Relaxed);
    RECORD.store(true, Ordering::Relaxed);
    let mut submitted = Vec::new();
    for i in 0..fps * 4 {
        let time = gst::ClockTime::from_nseconds(i * 1_000_000_000 / fps);
        let mut buffer = gst::Buffer::from_mut_slice(vec![128u8; 1280 * 720 * 3 / 2]);
        let frame = buffer.make_mut();
        frame.set_pts(time);
        frame.set_duration(gst::ClockTime::from_nseconds(1_000_000_000 / fps));
        ReferenceTimestampMeta::add(frame, &reference, gst::ClockTime::from_nseconds(i), None);
        std::thread::sleep(Duration::from_nanos(time.nseconds()).saturating_sub(start.elapsed()));
        if switches {
            if i == fps || i == 2 * fps + 1 {
                select(&client, CameraBackground::Blur(70));
            } else if i == 2 * fps || i == 3 * fps {
                select(&client, effect.clone());
            }
        }
        submitted.push(start.elapsed());
        src.push_buffer(buffer).unwrap();
    }
    src.end_of_stream().unwrap();
    let mut latency_us = Vec::new();
    let mut pts = Vec::new();
    let mut blanks = Vec::new();
    let mut distinct = std::collections::HashSet::new();
    while let Some((id, timestamp, elapsed)) = rx.recv_timeout(Duration::from_secs(3)).unwrap() {
        pts.push(timestamp);
        let Some(id) = id else {
            blanks.push(pts.len());
            continue;
        };
        distinct.insert(id);
        latency_us.push((elapsed - submitted[id.nseconds() as usize]).as_micros());
    }
    RECORD.store(false, Ordering::Relaxed);
    if let Some(limit) = limit {
        println!(
            "limiter in={} out={}",
            limit.property::<u64>("in"),
            limit.property::<u64>("out")
        );
    }
    let mut s = STATS.lock().unwrap();
    assert!(!enabled || s.composites > 0);
    assert!(!pts.is_empty());
    if enabled && !switches && blanks.is_empty() {
        assert_eq!(s.composites as u64, rate.property::<u64>("in"));
    }
    println!(
        "blank outputs {blanks:?} first processing {} us",
        s.processing_us.first().copied().unwrap_or_default()
    );
    let p = if s.processing_us.len() > 1 {
        percentiles_us(&mut s.processing_us[1..])
    } else {
        [0; 3]
    };
    println!(
        "fps={fps} {color} unique={} input={} dup={} drop={} out={} runs={} composites={} shared={} copies={} proc_us={p:?} latency_us={:?}",
        distinct.len(),
        rate.property::<u64>("in"),
        rate.property::<u64>("duplicate"),
        rate.property::<u64>("drop"),
        pts.len(),
        INFERENCES.load(Ordering::Relaxed),
        s.composites,
        s.shared,
        s.copies,
        percentiles_us(&mut latency_us)
    );
    assert!(
        pts.windows(2)
            .all(|w| (33_333_333..=33_333_334).contains(&(w[1] - w[0]).nseconds()))
    );
}
