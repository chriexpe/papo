//! A player's sound moving into a call and back, without devices: the player plays a WAV whose
//! every frame carries its own number, its own device and the call's speaker record which
//! frames they played and when, and a call opens and ends while it plays. The call takes the
//! sound only with an echo reference, so this needs `webrtcdsp`.

use std::sync::{Arc, Mutex, PoisonError};

use gstreamer as gst;
use gstreamer::prelude::*;
use papo_call::{GstreamerMediaFactory, LocalPlayback, MediaDevices, ReceiveSlots};
use papo_sdk::{
    CallAttemptId, InitialMediaSettings, MediaEngineFactory, MediaReportKind, MediaReportSink,
};
use tokio::time::Duration;

use super::gst_engine::GstEngine;
use super::sound_output::SoundOutputs;
use super::*;

const RATE: u64 = 48_000;

/// The fake speaker renders 1 ms buffers, but Windows can wake its clock thread
/// a whole 15.6 ms tick late. Request a matching timer only during the measurement.
#[cfg(windows)]
struct DeviceTimer;

#[cfg(windows)]
impl DeviceTimer {
    #[expect(unsafe_code, reason = "request the fake speaker's timer period")]
    fn start() -> Self {
        // SAFETY: The period is a value in milliseconds. Drop balances a successful request.
        assert_eq!(unsafe { windows::Win32::Media::timeBeginPeriod(1) }, 0);
        Self
    }
}

#[cfg(windows)]
impl Drop for DeviceTimer {
    #[expect(unsafe_code, reason = "release the fake speaker's timer period")]
    fn drop(&mut self) {
        // SAFETY: Only a successful request constructs the guard, with this same period.
        unsafe { windows::Win32::Media::timeEndPeriod(1) };
    }
}

/// Without a real sound device, macOS can coalesce the fake speaker's timers.
/// Request low-latency scheduling only while measuring a handover.
#[cfg(target_os = "macos")]
struct DeviceTimer(
    objc2::rc::Retained<objc2::runtime::ProtocolObject<dyn objc2::runtime::NSObjectProtocol>>,
);

#[cfg(target_os = "macos")]
impl DeviceTimer {
    fn start() -> Self {
        use objc2_foundation::{NSActivityOptions, NSProcessInfo, NSString};
        Self(
            NSProcessInfo::processInfo().beginActivityWithOptions_reason(
                NSActivityOptions::UserInitiatedAllowingIdleSystemSleep
                    | NSActivityOptions::LatencyCritical,
                &NSString::from_str("Measure audio handover between the player and the call"),
            ),
        )
    }
}

#[cfg(target_os = "macos")]
impl Drop for DeviceTimer {
    #[expect(
        unsafe_code,
        reason = "balance the low-latency activity for the fake speaker"
    )]
    fn drop(&mut self) {
        // SAFETY: This is the token returned by beginActivityWithOptions_reason, ended once.
        unsafe { objc2_foundation::NSProcessInfo::processInfo().endActivity(&self.0) };
    }
}

/// A 48 kHz stereo WAV of `seconds` whose frames count up from zero, each in two 14-bit halves
/// one higher than their value, so no frame is silence.
fn counting_wav(seconds: u64) -> Arc<[u8]> {
    let frames = seconds * RATE;
    let bytes = u32::try_from(frames * 4).unwrap();
    let mut wav = Vec::new();
    wav.extend(b"RIFF");
    wav.extend((36 + bytes).to_le_bytes());
    wav.extend(b"WAVEfmt ");
    wav.extend(16_u32.to_le_bytes());
    wav.extend(1_u16.to_le_bytes());
    wav.extend(2_u16.to_le_bytes());
    wav.extend(48_000_u32.to_le_bytes());
    wav.extend((48_000_u32 * 4).to_le_bytes());
    wav.extend(4_u16.to_le_bytes());
    wav.extend(16_u16.to_le_bytes());
    wav.extend(b"data");
    wav.extend(bytes.to_le_bytes());
    for n in 0..frames {
        for half in [n & 0x3fff, (n >> 14) & 0x3fff] {
            wav.extend(i16::try_from(half + 1).unwrap().to_le_bytes());
        }
    }
    Arc::from(wav)
}

/// The counting frames a sink played, each with the moment it played.
#[derive(Default)]
struct Heard(Mutex<Vec<(gst::ClockTime, u64)>>);

impl Heard {
    /// Wait for rendered samples, not a fixed delay after requesting a route.
    async fn wait_for_frames(&self, minimum: usize) {
        tokio::time::timeout(Duration::from_secs(5), async {
            while self.0.lock().unwrap_or_else(PoisonError::into_inner).len() < minimum {
                tokio::time::sleep(Duration::from_millis(5)).await;
            }
        })
        .await
        .expect("audio sink stalled");
    }

    fn frames(&self) -> Vec<(gst::ClockTime, u64)> {
        self.0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .clone()
    }

    /// A synchronised sink that records what it plays here, 1 ms at a time as a device plays
    /// it. A handoff records a whole buffer at its start, so measure more finely than the
    /// 5 ms limit on a move.
    fn sink(self: &Arc<Heard>) -> gst::Element {
        let pieces = gst::ElementFactory::make("audiobuffersplit")
            .property("output-buffer-duration", gst::Fraction::new(1, 1_000))
            .build()
            .unwrap();
        let sink = gst::ElementFactory::make("fakesink")
            .property("sync", true)
            .property("signal-handoffs", true)
            .build()
            .unwrap();
        let heard = Arc::clone(self);
        sink.connect("handoff", false, move |args| {
            let at = gst::SystemClock::obtain().time();
            let buffer = args[1].get::<gst::Buffer>().ok()?;
            let map = buffer.map_readable().ok()?;
            let mut heard = heard.0.lock().unwrap_or_else(PoisonError::into_inner);
            for [l0, l1, h0, h1] in map.as_chunks::<4>().0 {
                let low = i16::from_le_bytes([*l0, *l1]);
                let high = i16::from_le_bytes([*h0, *h1]);
                let (Ok(low), Ok(high)) = (u64::try_from(low), u64::try_from(high)) else {
                    continue;
                };
                if low > 0 && high > 0 {
                    heard.push((at, (low - 1) | ((high - 1) << 14)));
                }
            }
            None
        });
        let bin = gst::Bin::new();
        bin.add_many([&pieces, &sink]).unwrap();
        pieces.link(&sink).unwrap();
        let inlet = pieces.static_pad("sink").unwrap();
        bin.add_pad(&gst::GhostPad::with_target(&inlet).unwrap())
            .unwrap();
        bin.upcast()
    }
}

/// A call's devices: a speaker that records, no microphone (the call stays muted).
struct Speaker(Arc<Heard>);

impl MediaDevices for Speaker {
    fn speaker(&self) -> Option<gst::Element> {
        Some(self.0.sink())
    }
}

/// A player of the counting file whose own device records, and the handle calls offer it.
struct Rig {
    local: LocalPlayback,
    own: Arc<Heard>,
    /// How many times the player's own device's sink was made: once, plus once per move back.
    own_sinks: Arc<std::sync::atomic::AtomicUsize>,
    player: Box<dyn Player>,
}

impl Rig {
    /// `None`, saying so, where no call can take the sound (no `webrtcdsp`).
    fn new() -> Option<Rig> {
        Rig::playing(false)
    }

    /// A playing player, `muted` or not; `None` as [`Rig::new`].
    fn playing(muted: bool) -> Option<Rig> {
        let here = papo_call::init_gstreamer().is_ok() && papo_call::audio_processing_available();
        if !here {
            #[expect(clippy::print_stderr, reason = "a test that can't run here says so")]
            {
                eprintln!("not run: webrtcdsp is not installed");
            }
            return None;
        }
        let local = LocalPlayback::new();
        let own = Arc::new(Heard::default());
        let own_device = Arc::clone(&own);
        let own_sinks = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let made = Arc::clone(&own_sinks);
        let engine = GstEngine::with_own_device(
            local.clone(),
            Arc::new(move || {
                made.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                Ok(own_device.sink())
            }),
        );
        let player = engine.open(
            in_memory(counting_wav(4)),
            PlayerSetup {
                frame_px: None,
                playing: true,
                start_ms: 0,
                muted,
                volume: 1.0,
                looping: false,
            },
            None,
            Arc::new(|| {}),
        );
        Some(Rig {
            local,
            own,
            own_sinks,
            player,
        })
    }

    /// Opens a call whose speaker records into `in_call`, once it is offered to the player.
    async fn call(&self, in_call: &Arc<Heard>) -> Call {
        let factory = GstreamerMediaFactory::new(
            Arc::new(Speaker(Arc::clone(in_call))),
            ReceiveSlots::default(),
        )
        .with_local_playback(self.local.clone());
        let (reports, report) = MediaReportSink::channel(64);
        let lease = factory
            .start(
                CallAttemptId::from_raw(1),
                vec![],
                InitialMediaSettings::default(),
                reports,
            )
            .await
            .unwrap();
        while !self.local.route().through_call() {
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        Call { lease, report }
    }
}

struct Call {
    lease: Box<dyn papo_sdk::MediaLease>,
    report: tokio::sync::mpsc::Receiver<papo_sdk::MediaReport>,
}

impl Call {
    async fn end(mut self) {
        self.lease.stop();
        while let Some(report) = self.report.recv().await {
            if matches!(report.kind, MediaReportKind::Drained) {
                return;
            }
        }
    }
}

/// Where the frames heard in `order` don't follow one another.
fn moves(order: &[u64]) -> Vec<(u64, u64)> {
    order
        .windows(2)
        .filter(|pair| pair[1] != pair[0] + 1)
        .map(|pair| (pair[0], pair[1]))
        .collect()
}

/// Each sink stops partway through what it is playing, and the next starts where that is.
/// At most 5 ms of sound is heard again, and no more than 5 ms skipped.
fn assert_moves_clean(moves: &[(u64, u64)]) {
    let piece = RATE / 200;
    for (from, to) in moves {
        assert!(to + piece > *from, "heard again: {from} then {to}");
        assert!(*to <= from + piece, "skipped: {from} then {to}");
    }
}

#[tokio::test]
async fn a_player_s_sound_moves_into_a_call_and_back_never_heard_twice() {
    #[cfg(any(windows, target_os = "macos"))]
    let _timer = DeviceTimer::start();
    let Some(rig) = Rig::new() else {
        return;
    };
    rig.own.wait_for_frames(24_000).await;
    let in_call = Arc::new(Heard::default());
    let call = rig.call(&in_call).await;
    in_call.wait_for_frames(33_600).await;
    let before_return = rig.own.frames().len();
    call.end().await;
    rig.own.wait_for_frames(before_return + 12_000).await;
    assert_eq!(rig.player.status().state, PlayerState::Playing);
    drop(rig.player);

    let own = rig.own.frames();
    let in_call = in_call.frames();
    let (Some(first_in_call), Some(last_in_call)) = (in_call.first(), in_call.last()) else {
        panic!("the call played none of the player's sound");
    };
    let before: Vec<_> = own.iter().filter(|(at, _)| at < &first_in_call.0).collect();
    let after: Vec<_> = own.iter().filter(|(at, _)| at > &last_in_call.0).collect();
    assert_eq!(before.len() + after.len(), own.len(), "both played at once");
    assert!(!before.is_empty() && !after.is_empty());
    let before_frames: Vec<u64> = before.iter().map(|(_, n)| *n).collect();
    let in_call_frames: Vec<u64> = in_call.iter().map(|(_, n)| *n).collect();
    let after_frames: Vec<u64> = after.iter().map(|(_, n)| *n).collect();
    assert_eq!(moves(&before_frames), [], "discontinuity before call");
    assert_eq!(moves(&in_call_frames), [], "discontinuity in call");
    assert_eq!(moves(&after_frames), [], "discontinuity after call");
    let handovers = [
        (*before_frames.last().unwrap(), in_call_frames[0]),
        (*in_call_frames.last().unwrap(), after_frames[0]),
    ];
    assert_moves_clean(&handovers);
}

#[tokio::test]
async fn a_paused_player_moves_into_a_call_and_resumes_where_it_was() {
    #[cfg(any(windows, target_os = "macos"))]
    let _timer = DeviceTimer::start();
    let Some(rig) = Rig::new() else {
        return;
    };
    rig.own.wait_for_frames(19_200).await;
    rig.player.pause();
    tokio::time::timeout(Duration::from_secs(5), async {
        while rig.player.status().state != PlayerState::Paused {
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
    })
    .await
    .expect("player did not pause");
    let paused_at = gst::SystemClock::obtain().time();
    // Joining a call while it is paused, as joining pauses media sound.
    let in_call = Arc::new(Heard::default());
    let call = rig.call(&in_call).await;
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(rig.player.status().state, PlayerState::Paused);
    assert!(in_call.frames().is_empty(), "nothing plays while paused");
    rig.player.play();
    in_call.wait_for_frames(24_000).await;
    drop(rig.player);
    call.end().await;

    let own = rig.own.frames();
    let in_call = in_call.frames();
    assert!(
        own.iter().all(|(at, _)| *at < paused_at),
        "its own device stopped"
    );
    assert!(!in_call.is_empty(), "it resumed through the call");
    let order: Vec<u64> = own.iter().chain(in_call.iter()).map(|(_, n)| *n).collect();
    let moves = moves(&order);
    assert!(moves.len() <= 1, "moves: {moves:?}");
    assert_moves_clean(&moves);
}

#[tokio::test]
async fn a_call_that_refused_a_player_is_not_offered_it_again_but_the_next_call_is() {
    let Some(rig) = Rig::new() else {
        return;
    };
    let own_sinks = Arc::new(std::sync::atomic::AtomicUsize::new(0));
    let made = Arc::clone(&own_sinks);
    let outputs = SoundOutputs::new(
        rig.local.clone(),
        Arc::new(move || {
            made.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
            pipeline::make("fakesink")
        }),
    );
    let first = rig.call(&Arc::new(Heard::default())).await;
    let refusing = outputs.route();
    assert!(refusing.through_call());
    outputs.refuse(refusing);
    assert_eq!(outputs.route(), papo_call::PlaybackRoute::OWN_DEVICE);
    let route = outputs.sink(false).unwrap().route;
    assert_eq!(route, papo_call::PlaybackRoute::OWN_DEVICE);
    assert_eq!(own_sinks.load(std::sync::atomic::Ordering::Relaxed), 1);
    // Other players are still offered the call.
    assert!(outputs.for_player().route().through_call());
    first.end().await;
    let second = rig.call(&Arc::new(Heard::default())).await;
    assert!(outputs.route().through_call());
    assert!(outputs.sink(false).unwrap().route.through_call());
    second.end().await;
}

#[tokio::test]
async fn a_muted_player_stays_on_its_own_device_while_a_call_starts_and_ends() {
    let Some(rig) = Rig::playing(true) else {
        return;
    };
    tokio::time::sleep(Duration::from_millis(300)).await;
    let in_call = Arc::new(Heard::default());
    let call = rig.call(&in_call).await;
    tokio::time::sleep(Duration::from_millis(300)).await;
    call.end().await;
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(rig.player.status().state, PlayerState::Playing);
    drop(rig.player);

    // Never moved: one sink of its own all along, and the call never had its (silent) sound.
    assert_eq!(rig.own_sinks.load(std::sync::atomic::Ordering::Relaxed), 1);
    assert_eq!(in_call.frames().len(), 0, "the call never had its sound");
}

#[tokio::test]
async fn a_player_unmuted_during_a_call_moves_into_it_and_back_after() {
    let Some(rig) = Rig::playing(true) else {
        return;
    };
    tokio::time::sleep(Duration::from_millis(300)).await;
    let in_call = Arc::new(Heard::default());
    let call = rig.call(&in_call).await;
    tokio::time::sleep(Duration::from_millis(200)).await;
    rig.player.set_muted(false);
    tokio::time::sleep(Duration::from_millis(500)).await;
    let first_in_call = in_call.frames().first().copied();
    call.end().await;
    tokio::time::sleep(Duration::from_millis(400)).await;
    drop(rig.player);

    let Some((joined_at, _)) = first_in_call else {
        panic!("the call never had the unmuted player's sound");
    };
    // Heard only through the call while in it, then on its own device again.
    let own = rig.own.frames();
    assert!(
        own.iter().all(|(at, _)| *at > joined_at),
        "both played at once"
    );
    assert!(!own.is_empty(), "it went back to its own device");
    assert_eq!(rig.own_sinks.load(std::sync::atomic::Ordering::Relaxed), 2);
}
