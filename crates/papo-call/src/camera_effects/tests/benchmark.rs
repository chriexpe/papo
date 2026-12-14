//! Opt-in camera benchmarks for synthetic frame gaps and a six-second 720p30 NV12 clip.
//! Only the clip measures the capture queue through encoding, with concurrent Opus.

use super::*;
use std::collections::VecDeque;
use std::sync::atomic::{AtomicUsize, Ordering};

pub(in crate::camera_effects) static INFERENCES: AtomicUsize = AtomicUsize::new(0);
// Keep the two opt-in workloads from sharing CPU time or the inference counter.
static BENCHMARK: Mutex<()> = Mutex::new(());

#[derive(Default)]
struct Times {
    input: VecDeque<Instant>,
    start: Option<Instant>,
    memory: usize,
    changed: usize,
    processing_us: Vec<u128>,
    encoded_us: Vec<u128>,
    audio: Vec<Instant>,
    preview: usize,
}

fn watch(
    graph: &gst::Pipeline,
    element: &str,
    pad: &str,
    times: &Arc<Mutex<Times>>,
    record: fn(&mut Times, Instant, &gst::BufferRef),
) {
    let times = Arc::clone(times);
    graph
        .by_name(element)
        .unwrap()
        .static_pad(pad)
        .unwrap()
        .add_probe(gst::PadProbeType::BUFFER, move |_, info| {
            let now = Instant::now();
            record(&mut times.lock().unwrap(), now, info.buffer().unwrap());
            gst::PadProbeReturn::Ok
        });
}

fn percentiles_us(values: &mut [u128]) -> [u128; 3] {
    values.sort_unstable();
    [50, 95, 99].map(|p| values[(p * values.len()).div_ceil(100) - 1])
}

fn large_photo() -> CameraBackground {
    let mut jpeg = std::io::Cursor::new(Vec::new());
    decode_background(&CameraBackground::Hills)
        .unwrap()
        .resize_exact(3840, 2160, image::imageops::FilterType::Triangle)
        .write_to(&mut jpeg, image::ImageFormat::Jpeg)
        .unwrap();
    CameraBackground::Custom(jpeg.into_inner().into())
}

#[test]
#[ignore = "measures the processing cost of recurring gaps with a 4K custom image"]
fn slow_camera() {
    let _guard = BENCHMARK.lock().unwrap();
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    select(&client, large_photo());
    let state = effects.open().current().unwrap();
    let mut caps = caps("NV12", 1280, "bt601");
    caps.make_mut().set("height", 720i32);
    for rebuild in [true, false] {
        let mut processor = Processor::default();
        let mut samples_us = Vec::new();
        for index in 0..=100 {
            let mut buffer = gst::Buffer::from_mut_slice(vec![128u8; 1280 * 720 * 3 / 2]);
            buffer
                .make_mut()
                .set_pts(gst::ClockTime::from_mseconds(index * 333));
            let start = Instant::now();
            if rebuild {
                // Include teardown in the old behavior's cost on the streaming thread.
                processor = Processor::default();
            }
            let status = process_ready(&mut processor, &state, &caps, &mut buffer).unwrap();
            let elapsed_us = start.elapsed().as_micros();
            if index == 0 {
                eprintln!("first frame {status:?}: {elapsed_us} us");
            } else {
                samples_us.push(elapsed_us);
            }
        }
        eprintln!(
            "rebuild={rebuild} p50/p95/p99 (us): {:?}",
            percentiles_us(&mut samples_us)
        );
    }
}

#[test]
#[ignore = "requires PAPO_CAMERA_NV12, real-time clock and a local encoder"]
fn camera_clip() {
    let _guard = BENCHMARK.lock().unwrap();
    let path = std::env::var("PAPO_CAMERA_NV12").unwrap();
    assert_eq!(
        std::fs::metadata(&path).unwrap().len(),
        180 * 1280 * 720 * 3 / 2
    );
    let mode = std::env::var("PAPO_EFFECT").unwrap_or_else(|_| "off".into());
    let effect = match mode.as_str() {
        "off" => CameraBackground::Off,
        "blur" => CameraBackground::Blur(70),
        "image" => CameraBackground::Hills,
        _ => panic!("expected off, blur or image"),
    };
    let encoder = match std::env::var("PAPO_ENCODER").as_deref() {
        Ok("va") => "vah264enc b-frames=0",
        Ok("vp8") => {
            "videoconvert ! video/x-raw,format=I420 ! vp8enc deadline=1 cpu-used=8 threads=4"
        }
        _ => "x264enc tune=zerolatency speed-preset=ultrafast",
    };
    let color = match std::env::var("PAPO_COLOR").as_deref() {
        Ok("bt709") => "bt709",
        _ => "bt601",
    };
    let dir = tempfile::tempdir().unwrap();
    let (client, effects) = open(dir.path());
    select(&client, effect);
    let (dsp, reference) = if std::env::var_os("PAPO_CAMERA_DSP").is_some() {
        (
            "webrtcdsp probe=echo echo-cancel=true noise-suppression=true noise-suppression-level=high gain-control=false high-pass-filter=false !",
            "audiotestsrc is-live=true num-buffers=300 samplesperbuffer=960 freq=330 ! audio/x-raw,format=S16LE,rate=48000,channels=1 ! webrtcechoprobe name=echo ! fakesink sync=false async=false",
        )
    } else {
        ("", "")
    };
    let description = format!(
        "filesrc name=clip ! rawvideoparse width=1280 height=720 format=nv12 framerate=30/1 colorimetry={color} ! \
         identity sync=true name=capture ! queue max-size-buffers=2 leaky=downstream ! \
         videoconvert ! videoscale ! videorate name=rate ! video/x-raw,format=NV12,width=1280,height=720,framerate=30/1 ! \
         tee name=split split. ! queue max-size-buffers=1 leaky=downstream ! videoconvert ! video/x-raw,format=NV12 ! \
         fakesink name=preview sync=false async=false split. ! queue name=pending max-size-buffers=2 leaky=downstream ! \
         {encoder} ! fakesink name=encoded sync=false async=false \
         audiotestsrc is-live=true num-buffers=300 samplesperbuffer=960 ! audio/x-raw,rate=48000 ! \
         {dsp} opusenc ! fakesink name=audio sync=false async=false {reference}"
    );
    let graph = gst::parse::launch(&description)
        .unwrap()
        .downcast::<gst::Pipeline>()
        .unwrap();
    graph
        .by_name("clip")
        .unwrap()
        .set_property("location", path);
    let times = Arc::new(Mutex::new(Times::default()));
    watch(&graph, "capture", "src", &times, |t, now, _| {
        t.input.push_back(now)
    });
    watch(&graph, "rate", "sink", &times, |t, now, buffer| {
        t.memory = buffer.peek_memory(0).as_ptr() as usize;
        t.start = Some(now)
    });
    let capture = Arc::new(effects.open());
    install(&graph.by_name("rate").unwrap(), capture.clone()).unwrap();
    let pending = graph.by_name("pending").unwrap();
    pending
        .static_pad("sink")
        .unwrap()
        .add_probe(gst::PadProbeType::BUFFER, move |_, info| {
            if delivery::handoff(info.buffer_mut().unwrap().make_mut(), &capture) {
                gst::PadProbeReturn::Ok
            } else {
                gst::PadProbeReturn::Drop
            }
        })
        .unwrap();
    delivery::guard(&pending).unwrap();
    watch(&graph, "rate", "sink", &times, |t, now, buffer| {
        t.changed += usize::from(t.memory != buffer.peek_memory(0).as_ptr() as usize);
        if let Some(start) = t.start.take() {
            t.processing_us.push(now.duration_since(start).as_micros());
        }
    });
    watch(&graph, "encoded", "sink", &times, |t, now, _| {
        if let Some(start) = t.input.pop_front() {
            t.encoded_us.push(now.duration_since(start).as_micros());
        }
    });
    watch(&graph, "preview", "sink", &times, |t, _, _| t.preview += 1);
    watch(&graph, "audio", "sink", &times, |t, now, _| {
        t.audio.push(now)
    });
    INFERENCES.store(0, Ordering::Relaxed);
    graph.set_state(gst::State::Playing).unwrap();
    let end = graph.bus().unwrap().timed_pop_filtered(
        gst::ClockTime::from_seconds(12),
        &[gst::MessageType::Eos, gst::MessageType::Error],
    );
    let rate = graph.by_name("rate").unwrap();
    let received = rate.property::<u64>("in");
    let duplicates = rate.property::<u64>("duplicate");
    let dropped = rate.property::<u64>("drop");
    graph.set_state(gst::State::Null).unwrap();
    assert_eq!(end.unwrap().type_(), gst::MessageType::Eos);
    let mut t = times.lock().unwrap();
    let mut audio_us: Vec<_> = t
        .audio
        .windows(2)
        .map(|pair| pair[1].duration_since(pair[0]).as_micros())
        .collect();
    let status = effects.subscribe().borrow().status;
    assert!(matches!(status, Status::Full | Status::Light) || mode == "off");
    let processing = percentiles_us(&mut t.processing_us[1..]);
    println!(
        "{mode} {color} {encoder} level={status:?} input={received} duplicated={duplicates} dropped={dropped} changed_memory={} runs={} preview={} encoded={} opus={} cold_us={} processing_us={:?} opus_gap_us={:?}",
        t.changed,
        INFERENCES.load(Ordering::Relaxed),
        t.preview,
        t.encoded_us.len(),
        t.audio.len(),
        t.processing_us[0],
        processing,
        percentiles_us(&mut audio_us)
    );
    // FIFO timing is valid only when nothing was dropped and no B-frames reorder the output.
    if received == 180 && duplicates == 0 && dropped == 0 && t.encoded_us.len() == 180 {
        println!(
            "capture_to_encoded_us={:?}",
            percentiles_us(&mut t.encoded_us)
        );
    }
}

mod cadence;
pub(in crate::camera_effects) use cadence::{finish, start};
