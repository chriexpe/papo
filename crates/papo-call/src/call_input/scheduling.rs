//! Schedule decoded PCM on the call clock, independently of when the player submits it.
use gst_app::AppSrc;
use gstreamer as gst;
use gstreamer_app as gst_app;
use gstreamer_base::prelude::*;

/// One period the mixer might have produced already and one to deliver
/// the first buffer. Only local media pays this startup cost.
pub(super) const MIXER_LEAD: gst::ClockTime = gst::ClockTime::from_mseconds(20);

/// Read four 40 ms buffers ahead to cover coalesced clock wakeups. This
/// changes when PCM is submitted, never when it is due on the speaker.
pub(super) const READ_AHEAD: gst::ClockTime = gst::ClockTime::from_mseconds(160);

/// How much later than the end of the one before it a buffer may come and still follow it
/// directly. Later means a pause or a seek: the sound starts a new run.
const RUN_TOLERANCE: gst::ClockTime = gst::ClockTime::from_mseconds(20);

/// Translate the sample's running time between pipelines on the same
/// system clock. BaseSink's timestamp offset advances the callback only.
pub(super) fn mixer_time(
    sink: &gst_app::AppSink,
    sample: &gst::Sample,
    source: &AppSrc,
) -> Option<gst::ClockTime> {
    let segment = sample.segment()?.downcast_ref::<gst::ClockTime>()?;
    let running = segment.to_running_time(sample.buffer()?.pts()?)?;
    let latency = sink
        .dynamic_cast_ref::<gstreamer_base::BaseSink>()?
        .latency();
    let due = sink
        .base_time()?
        .saturating_add(running)
        .saturating_add(latency);
    Some(
        due.saturating_sub(source.base_time()?)
            .saturating_sub(sink.render_delay())
            .saturating_add(MIXER_LEAD),
    )
}

/// Play adjacent buffers back to back, even across a latency adjustment.
/// A pause or seek starts a new run at its own presentation time.
pub(super) fn next_start(
    target: gst::ClockTime,
    after_last: Option<gst::ClockTime>,
    now: gst::ClockTime,
) -> (gst::ClockTime, bool) {
    match after_last {
        // Opening an input can itself consume the first buffer's lead.
        None => (target.max(now + MIXER_LEAD), true),
        Some(next) if next + RUN_TOLERANCE >= target => (next, false),
        _ => (target, true),
    }
}
