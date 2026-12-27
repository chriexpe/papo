//! A [`Cut`] attached to a pad: each buffer's running time read from the pad's segment and the
//! verdict applied. At the end, the stream downstream gets its end of stream and the pad
//! upstream is told so (the probe handles the buffer and returns end of stream), so a demuxer
//! stops reading once every stream it feeds has ended. An exact audio cut also narrows the
//! segment going downstream to the range, so its encoder clips the edge buffers to the sample.
//!
//! Owns the pad probe. The decisions are `cut`'s.

use super::cut::{Cut, Times, Verdict};
use gstreamer as gst;
use gstreamer::prelude::*;
use std::sync::{Arc, Mutex, PoisonError};

/// Applies `cut` to every buffer leaving `pad`.
pub(super) fn attach(pad: &gst::Pad, cut: Cut) {
    let state = Arc::new(Mutex::new(Gate {
        cut,
        segment: None,
        ended: false,
    }));
    pad.add_probe(
        gst::PadProbeType::BUFFER | gst::PadProbeType::EVENT_DOWNSTREAM,
        move |pad, info| {
            let mut gate = state.lock().unwrap_or_else(PoisonError::into_inner);
            if let Some(gst::PadProbeData::Event(event)) = &mut info.data {
                return gate.event(event);
            }
            let Some(buffer) = info.buffer() else {
                return gst::PadProbeReturn::Ok;
            };
            match gate.verdict(buffer) {
                Verdict::Keep => gst::PadProbeReturn::Ok,
                Verdict::Drop => gst::PadProbeReturn::Drop,
                Verdict::End => {
                    if !gate.ended {
                        gate.ended = true;
                        drop(gate);
                        if let Some(peer) = pad.peer() {
                            peer.send_event(gst::event::Eos::new());
                        }
                    }
                    // Handled, the buffer is consumed here and the flow returned upstream is
                    // the end of stream (a drop would answer OK and keep the demuxer reading).
                    info.data = None;
                    info.flow_res = Err(gst::FlowError::Eos);
                    gst::PadProbeReturn::Handled
                }
            }
        },
    );
}

struct Gate {
    cut: Cut,
    segment: Option<gst::FormattedSegment<gst::ClockTime>>,
    /// Its end of stream has gone downstream.
    ended: bool,
}

impl Gate {
    fn event(&mut self, event: &mut gst::Event) -> gst::PadProbeReturn {
        match event.view() {
            gst::EventView::Segment(segment) => {
                let Some(segment) = segment.segment().downcast_ref::<gst::ClockTime>() else {
                    return gst::PadProbeReturn::Ok;
                };
                self.segment = Some(segment.clone());
                if let Some((start_ns, end_ns)) = self.cut.clipped_to()
                    && let Some(narrowed) = narrowed(segment, start_ns, end_ns)
                {
                    *event = gst::event::Segment::builder(&narrowed)
                        .seqnum(event.seqnum())
                        .build();
                }
                gst::PadProbeReturn::Ok
            }
            // Only one end of stream goes downstream.
            gst::EventView::Eos(_) if self.ended => gst::PadProbeReturn::Drop,
            _ => gst::PadProbeReturn::Ok,
        }
    }

    fn verdict(&mut self, buffer: &gst::BufferRef) -> Verdict {
        if self.ended {
            return Verdict::End;
        }
        let Some(pts) = buffer.pts() else {
            // Untimed: kept only once its stream has started, which the cut can't tell; the
            // parsers time every frame the containers here carry.
            return Verdict::Drop;
        };
        let running = |time: gst::ClockTime| match &self.segment {
            Some(segment) => match segment.to_running_time_full(time) {
                Some(gst::Signed::Positive(running)) => Some(running.nseconds()),
                _ => None,
            },
            None => Some(time.nseconds()),
        };
        let keyframe = !buffer.flags().contains(gst::BufferFlags::DELTA_UNIT);
        let duration_ns = buffer.duration().map_or(0, gst::ClockTime::nseconds);
        let Some(pts_ns) = running(pts) else {
            return self.cut.verdict(Times {
                pts_ns: 0,
                dts_ns: 0,
                duration_ns,
                keyframe,
                before_segment: true,
            });
        };
        let dts_ns = buffer.dts().and_then(running).unwrap_or(pts_ns);
        self.cut.verdict(Times {
            pts_ns,
            dts_ns,
            duration_ns,
            keyframe,
            before_segment: false,
        })
    }
}

/// `segment` narrowed to the running times `start_ns` to `end_ns`, every running time inside
/// unchanged: what a downstream encoder clips its input to. `None` when the segment can't be
/// narrowed (another rate, or the range outside it).
fn narrowed(
    segment: &gst::FormattedSegment<gst::ClockTime>,
    start_ns: u64,
    end_ns: Option<u64>,
) -> Option<gst::FormattedSegment<gst::ClockTime>> {
    #[expect(
        clippy::float_cmp,
        reason = "an exact rate of one, as segments state it"
    )]
    let plain = segment.rate() == 1.0 && segment.applied_rate() == 1.0;
    if !plain {
        return None;
    }
    let first = segment.start()?;
    // A range from before the segment keeps the segment's own start.
    let start = segment
        .position_from_running_time(gst::ClockTime::from_nseconds(start_ns))
        .filter(|start| *start >= first)
        .unwrap_or(first);
    let moved = start.checked_sub(first)?;
    let mut narrowed = segment.clone();
    narrowed.set_start(start);
    narrowed.set_base(segment.base()? + moved);
    narrowed.set_time(segment.time()? + moved);
    if let Some(end_ns) = end_ns {
        let stop = segment.position_from_running_time(gst::ClockTime::from_nseconds(end_ns))?;
        narrowed.set_stop(stop);
    }
    Some(narrowed)
}

#[cfg(test)]
mod tests {
    //! Narrowing keeps every running time and moves only the edges.

    use super::*;

    #[test]
    fn a_narrowed_segment_keeps_running_times_and_clips_to_the_range() {
        gst::init().unwrap();
        let mut segment = gst::FormattedSegment::<gst::ClockTime>::new();
        segment.set_start(gst::ClockTime::from_mseconds(100));
        segment.set_base(gst::ClockTime::from_mseconds(40));
        let narrowed = narrowed(&segment, 2_000_000_000, Some(3_000_000_000)).unwrap();
        let position = gst::ClockTime::from_mseconds(2_500);
        assert_eq!(
            narrowed.to_running_time(position),
            segment.to_running_time(position)
        );
        assert_eq!(
            narrowed.to_running_time(narrowed.start().unwrap()),
            Some(gst::ClockTime::from_seconds(2))
        );
        assert_eq!(
            narrowed.to_running_time(narrowed.stop().unwrap()),
            Some(gst::ClockTime::from_seconds(3))
        );
    }
}
