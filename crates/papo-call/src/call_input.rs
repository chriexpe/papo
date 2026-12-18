//! Papo's own playback entering a call: each player's input on the call's mixer, and the sink
//! that feeds it from the player's pipeline. Which call takes the sound, and when players move,
//! is `local_playback.rs`'s.
//!
//! Read local media ahead of its presentation time. The player and call
//! share a clock, so a sample's presentation time maps directly to mixer
//! time regardless of when a callback wakes up. Only the device latency
//! and mixer lead delay video. A stall beyond the read-ahead window can
//! still drop overdue sound to restore sync.
//!
//! The call speaker reports its position on the mixer timeline. Each input
//! keeps the matching media times so a player can resume at the actual cut,
//! even if the speaker took time to shut down or the player was paused.
//!
//! An input is opened by its player's first sound and closed with its sink, or with the call.
//! When one can't be opened while the call runs, the sink says so once, on its player's bus
//! ([`REFUSED`]), so the player can take its sound back to its own device; the call goes on.
//! A call that is stopping refuses quietly: it tells its players itself.
//! A quiet input never holds the call back: it declares no latency of its own and no limit on
//! how long the mixer may wait (a limit below the mixer's latency stops the call's sound;
//! measured), so the mixer plays on without it. Its queue is bounded and drops its oldest sound,
//! so neither pipeline ever waits on the other.

mod scheduling;
mod timeline;

use crate::{
    diagnostics,
    mic::pcm_caps,
    pipeline::{Branch, MediaResult, RequestedPad, element, filter},
};
use gst_app::AppSrc;
use gstreamer as gst;
use gstreamer_app as gst_app;
use gstreamer_base::prelude::*;
use papo_sdk::MediaFatalError;
use scheduling::{MIXER_LEAD, READ_AHEAD, mixer_time, next_start};
use std::{
    collections::HashMap,
    sync::{
        Arc, Mutex, MutexGuard, OnceLock, PoisonError, Weak,
        atomic::{AtomicU64, Ordering},
    },
};
use timeline::Timeline;

/// The bytes in one second of the call's format (`pcm_caps`: 48 kHz, two 16-bit channels), to
/// time a buffer that comes without a length.
const BYTES_PER_SECOND: u64 = 48_000 * 2 * 2;

/// The most sound an input holds for the mixer: one second.
const INPUT_QUEUE_BYTES: u64 = BYTES_PER_SECOND;

/// The name of the element message a call's sink posts, once, when the call couldn't take its
/// sound.
pub(crate) const REFUSED: &str = "papo-call-sink-refused";

/// Why a call took no input.
#[derive(Debug, PartialEq, Eq)]
enum Refusal {
    /// The call is stopping.
    Closed,
    /// The input couldn't be built or linked into the mixer.
    Failed,
}

/// The players' inputs on one call's mixer.
pub(crate) struct CallInputs {
    /// The call's latency in nanoseconds, as last worked out by its engine.
    latency_ns: AtomicU64,
    state: Mutex<InputsState>,
    stopped: OnceLock<gst::ClockTime>,
}

struct InputsState {
    /// The call's graph and mixer, until the call closes its inputs.
    graph: Option<(gst::Pipeline, gst::Element)>,
    /// Each open input's source, on its way into the mixer.
    open: HashMap<u64, Branch>,
    next: u64,
}

impl CallInputs {
    pub fn new(graph: &gst::Pipeline, mixer: &gst::Element) -> Arc<Self> {
        Arc::new(Self {
            latency_ns: AtomicU64::new(0),
            stopped: OnceLock::new(),
            state: Mutex::new(InputsState {
                graph: Some((graph.clone(), mixer.clone())),
                open: HashMap::new(),
                next: 0,
            }),
        })
    }

    /// Records the call's latency: what each sink takes ahead from now on.
    pub fn set_latency(&self, latency: gst::ClockTime) {
        self.latency_ns.store(latency.nseconds(), Ordering::Relaxed);
    }

    /// Publish the final mixer position before the players are told to move.
    pub fn stopped_at(&self, position: gst::ClockTime) {
        let _ = self.stopped.set(position);
    }

    /// How far ahead of video the sink takes local audio.
    fn render_delay(&self) -> gst::ClockTime {
        gst::ClockTime::from_nseconds(self.latency_ns.load(Ordering::Relaxed)) + MIXER_LEAD
    }

    /// Whether the call still takes new sound.
    pub fn is_open(&self) -> bool {
        self.lock().graph.is_some()
    }

    /// Closes every input and takes no new one: the call is ending.
    pub fn close(&self) {
        let closed = {
            let mut state = self.lock();
            state.graph = None;
            std::mem::take(&mut state.open)
        };
        // Outside the lock: stopping an input waits for its streaming thread.
        drop(closed);
    }

    /// A new input on the mixer.
    ///
    /// # Errors
    /// The call closed its inputs, or the input can't be built or linked.
    fn open_input(&self) -> Result<(u64, AppSrc), Refusal> {
        let mut state = self.lock();
        let (graph, mixer) = state.graph.clone().ok_or(Refusal::Closed)?;
        let source = input_source();
        let target = RequestedPad::new(&mixer, "sink_%u").map_err(|_| Refusal::Failed)?;
        let branch = Branch::attach(&graph, vec![source.clone().upcast()], None, Some(target))
            .map_err(|_| Refusal::Failed)?;
        let key = state.next;
        state.next += 1;
        state.open.insert(key, branch);
        Ok((key, source))
    }

    fn close_input(&self, key: u64) {
        let closed = self.lock().open.remove(&key);
        drop(closed);
    }

    fn lock(&self) -> MutexGuard<'_, InputsState> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// A live source of the call's format that declares no latency and no limit, and drops its
/// oldest sound when full.
fn input_source() -> AppSrc {
    AppSrc::builder()
        .caps(&pcm_caps())
        .format(gst::Format::Time)
        .is_live(true)
        .do_timestamp(false)
        .min_latency(0)
        .max_latency(-1)
        .max_bytes(INPUT_QUEUE_BYTES)
        .block(false)
        .leaky_type(gst_app::AppLeakyType::Downstream)
        .build()
}

/// The sink a player's sound enters `inputs`' call through.
pub(crate) fn handoff_sink(inputs: Arc<CallInputs>) -> MediaResult<(gst::Element, PlaybackCursor)> {
    let early_ns = -i64::try_from(READ_AHEAD.nseconds()).unwrap_or(i64::MAX);
    let sink = gst_app::AppSink::builder()
        .sync(true)
        .enable_last_sample(false)
        .max_buffers(1)
        .ts_offset(early_ns)
        // BaseSink measures lateness against the earlier submission time.
        .max_lateness(i64::try_from((READ_AHEAD + MIXER_LEAD).nseconds()).unwrap_or(i64::MAX))
        .build();
    sink.set_render_delay(inputs.render_delay());
    let handoff = Arc::new(Mutex::new(Handoff {
        inputs,
        input: Input::Unopened,
        next: None,
        timeline: Timeline::default(),
    }));
    let cursor = PlaybackCursor(Arc::downgrade(&handoff));
    let seek = Arc::clone(&handoff);
    let weak_sink = sink.downgrade();
    sink.static_pad("sink")
        .ok_or(MediaFatalError::Internal)?
        .add_probe(
            gst::PadProbeType::EVENT_DOWNSTREAM | gst::PadProbeType::EVENT_FLUSH,
            move |_, probe| {
                if let Some(sink) = weak_sink.upgrade() {
                    match probe.event().map(|event| event.type_()) {
                        // A seek also invalidates media already queued in the other pipeline.
                        Some(gst::EventType::FlushStop) => {
                            reset_input(&seek);
                            sink.set_ts_offset(early_ns);
                        }
                        // Wait through the device delay before a loop or close can cut off the tail.
                        Some(gst::EventType::Eos) => sink.set_ts_offset(
                            i64::try_from(sink.render_delay().nseconds()).unwrap_or(i64::MAX),
                        ),
                        _ => {}
                    }
                }
                gst::PadProbeReturn::Ok
            },
        );
    sink.set_callbacks(
        gst_app::AppSinkCallbacks::builder()
            .new_sample(move |sink| {
                let sample = sink.pull_sample().map_err(|_| gst::FlowError::Flushing)?;
                if let Some(buffer) = sample.buffer_owned() {
                    handoff
                        .lock()
                        .unwrap_or_else(PoisonError::into_inner)
                        .deliver(sink, buffer, &sample);
                }
                Ok(gst::FlowSuccess::Ok)
            })
            .build(),
    );
    let chain = [
        element("audioconvert")?,
        element("audioresample")?,
        filter(&pcm_caps())?,
        sink.upcast(),
    ];
    let bin = gst::Bin::new();
    bin.add_many(&chain)
        .map_err(|_| MediaFatalError::Internal)?;
    gst::Element::link_many(&chain).map_err(|_| MediaFatalError::Internal)?;
    let inlet = chain[0]
        .static_pad("sink")
        .ok_or(MediaFatalError::Internal)?;
    let ghost = gst::GhostPad::with_target(&inlet).map_err(|_| MediaFatalError::Internal)?;
    bin.add_pad(&ghost).map_err(|_| MediaFatalError::Internal)?;
    Ok((bin.upcast(), cursor))
}

/// The handover point of one player in one call. This never owns the sink.
#[derive(Clone)]
pub struct PlaybackCursor(Weak<Mutex<Handoff>>);

impl PlaybackCursor {
    /// The first unplayed position on the media timeline, once the speaker
    /// stops. Fall back to the player position if the sink has no timing.
    #[must_use]
    pub fn resume_at(&self) -> Option<gst::ClockTime> {
        let handoff = self.0.upgrade()?;
        let handoff = handoff.lock().unwrap_or_else(PoisonError::into_inner);
        handoff.timeline.position(*handoff.inputs.stopped.get()?)
    }
}

/// One sink's side of its input.
struct Handoff {
    inputs: Arc<CallInputs>,
    input: Input,
    /// Where the buffer after the last one starts, in the call's running time.
    next: Option<gst::ClockTime>,
    timeline: Timeline,
}

/// Replace just this player's input on the next sample. Flushing the
/// mixer would also discard remote voices and other players' sound.
fn reset_input(handoff: &Mutex<Handoff>) {
    let (inputs, key) = {
        let mut state = handoff.lock().unwrap_or_else(PoisonError::into_inner);
        state.timeline.clear();
        state.next = None;
        let Input::Open(key, _) = state.input else {
            return;
        };
        state.input = Input::Unopened;
        (Arc::clone(&state.inputs), key)
    };
    inputs.close_input(key);
}

impl Handoff {
    /// Deliver in mixer time, preserving the player's matching stream position.
    fn deliver(&mut self, sink: &gst_app::AppSink, mut buffer: gst::Buffer, sample: &gst::Sample) {
        if matches!(self.input, Input::Unopened) {
            self.input = match self.inputs.open_input() {
                Ok((key, source)) => Input::Open(key, source),
                Err(refusal) => {
                    if refusal == Refusal::Failed {
                        diagnostics::playback_input_refused();
                        let refused =
                            gst::message::Element::builder(gst::Structure::new_empty(REFUSED))
                                .src(sink)
                                .build();
                        let _ = sink.post_message(refused);
                    }
                    Input::Refused
                }
            };
        }
        let Input::Open(_, source) = &self.input else {
            return;
        };
        let Some(now) = source.current_running_time() else {
            return;
        };
        let target = mixer_time(sink, sample, source).unwrap_or(now + MIXER_LEAD);
        let delay = self.inputs.render_delay();
        if sink.render_delay() != delay {
            sink.set_render_delay(delay);
        }
        let media_start = sample
            .segment()
            .and_then(|seg| seg.downcast_ref::<gst::ClockTime>())
            .and_then(|seg| seg.to_stream_time(buffer.pts()));
        let duration = buffer.duration().unwrap_or_else(|| {
            gst::ClockTime::from_nseconds(
                gst::ClockTime::SECOND.nseconds() * buffer.size() as u64 / BYTES_PER_SECOND,
            )
        });
        let (start, new_run) = next_start(target, self.next, now);
        let mixer_end = start + duration;
        let stamped = buffer.make_mut();
        stamped.set_pts(start);
        stamped.set_dts(gst::ClockTime::NONE);
        stamped.set_duration(duration);
        if new_run {
            stamped.set_flags(gst::BufferFlags::DISCONT);
        }
        // Refused only while the call stops: its sound ends anyway.
        if source.push_buffer(buffer).is_ok() {
            self.next = Some(mixer_end);
            if let Some(at) = media_start {
                self.timeline
                    .record(at, duration, mixer_end, new_run, now.saturating_sub(delay));
            } else {
                self.timeline.clear();
            }
        }
    }
}

/// A sink's input on the call's mixer.
enum Input {
    /// No sound came yet.
    Unopened,
    /// Open, by its key among the call's inputs.
    Open(u64, AppSrc),
    /// The call had closed its inputs, or one couldn't be built (said once, on the player's
    /// bus): the sink's sound goes nowhere until its player moves it, and nothing is tried
    /// again.
    Refused,
}

impl Drop for Handoff {
    fn drop(&mut self) {
        if let Input::Open(key, _) = self.input {
            self.inputs.close_input(key);
        }
    }
}

#[cfg(test)]
mod tests;
