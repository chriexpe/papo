//! Opt-in check that the production call engine runs on this image's plugins. Devices are
//! synthetic and nobody answers: it covers the engine's graph, a microphone line through echo
//! cancellation, the SDP offer, ICE gathering and the release, not real capture, transport or a
//! server.

use gstreamer::{Element, ElementFactory};
use papo_call::{GstreamerMediaFactory, MediaDevices, ReceiveSlots};
use papo_sdk::{
    CallAttemptId, CaptureState, InitialMediaSettings, MediaCommand, MediaEngineFactory,
    MediaReport, MediaReportKind, MediaReportSink, VideoCodec,
};
use std::{panic::catch_unwind, sync::Arc, time::Duration};
use tokio::sync::mpsc;

/// How long each wait may take, on a Simulator that shares a runner's three cores.
const PATIENCE: Duration = Duration::from_secs(20);
const QUEUED_REPORTS: usize = 256;

/// Where the synthetic call stopped. The values are the C contract of [`papo_ios_call_proof`].
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
enum Failure {
    Unavailable = 1,
    NotStarted = 2,
    Incomplete = 3,
    NotDrained = 4,
}

/// Runs one synthetic call until its microphone is open and it has an offer and an ICE candidate,
/// then releases it. Returns 0, or the [`Failure`] it stopped at. Blocks its thread, for a minute
/// at most.
#[unsafe(no_mangle)]
pub extern "C" fn papo_ios_call_proof() -> i32 {
    if !crate::papo_ios_initialize() {
        return Failure::Unavailable as i32;
    }
    match catch_unwind(run) {
        Ok(Ok(())) => 0,
        Ok(Err(failure)) => failure as i32,
        Err(_) => Failure::Unavailable as i32,
    }
}

fn run() -> Result<(), Failure> {
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_time()
        .build()
        .map_err(|_| Failure::Unavailable)?;
    let result = runtime.block_on(call());
    // An engine that never lets go would hold an ordinary drop forever and hide its own failure.
    runtime.shutdown_background();
    result
}

async fn call() -> Result<(), Failure> {
    let factory = GstreamerMediaFactory::new(Arc::new(SyntheticDevices), ReceiveSlots::default());
    let (sink, mut reports) = MediaReportSink::channel(QUEUED_REPORTS);
    let settings = InitialMediaSettings {
        muted: false,
        ..InitialMediaSettings::default()
    };
    let start = factory.start(CallAttemptId::from_raw(1), Vec::new(), settings, sink);
    let lease = tokio::time::timeout(PATIENCE, start)
        .await
        .map_err(|_| Failure::NotStarted)?
        .map_err(|_| Failure::NotStarted)?;
    let negotiation = MediaCommand::StartNegotiation {
        video_codec: VideoCodec::Vp8,
    };
    let complete = lease.send(negotiation).is_ok() && negotiates(&mut reports).await;
    lease.stop();
    let drained = drained(&mut reports).await;
    match (complete, drained) {
        (false, _) => Err(Failure::Incomplete),
        (true, false) => Err(Failure::NotDrained),
        (true, true) => Ok(()),
    }
}

/// Whether the engine reports an open microphone, its offer and a local ICE candidate in time, in
/// any order.
async fn negotiates(reports: &mut mpsc::Receiver<MediaReport>) -> bool {
    let (mut microphone, mut offer, mut candidate) = (false, false, false);
    let wait = async {
        while let Some(report) = reports.recv().await {
            match report.kind {
                MediaReportKind::MicCapture(state) => microphone = state == CaptureState::Active,
                MediaReportKind::LocalOffer { .. } => offer = true,
                MediaReportKind::LocalIceCandidate { .. } => candidate = true,
                MediaReportKind::Fatal(_) => return false,
                _ => {}
            }
            if microphone && offer && candidate {
                return true;
            }
        }
        false
    };
    tokio::time::timeout(PATIENCE, wait).await.unwrap_or(false)
}

/// Whether the stopped engine confirms in time that it released everything.
async fn drained(reports: &mut mpsc::Receiver<MediaReport>) -> bool {
    let wait = async {
        while let Some(report) = reports.recv().await {
            if matches!(report.kind, MediaReportKind::Drained) {
                return true;
            }
        }
        false
    };
    tokio::time::timeout(PATIENCE, wait).await.unwrap_or(false)
}

/// A generated tone in place of the microphone, and a speaker that discards the sound.
struct SyntheticDevices;

impl MediaDevices for SyntheticDevices {
    fn microphone(&self) -> Option<Element> {
        ElementFactory::make("audiotestsrc")
            .property("is-live", true)
            .build()
            .ok()
    }

    fn speaker(&self) -> Option<Element> {
        ElementFactory::make("fakesink")
            .property("sync", false)
            .property("async", false)
            .build()
            .ok()
    }
}
