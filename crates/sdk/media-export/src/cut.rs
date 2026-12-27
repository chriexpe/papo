//! Which buffers a job keeps, decided one buffer at a time on running times in nanoseconds, so
//! the muxer never sees what lies outside the range and no seek runs (a seek through a running
//! muxer is refused or breaks the file).
//!
//! - A **copy** starts each video stream at the keyframe at or before the range's start and
//!   ends it, in decode order, at the first frame shown past the range, so every kept frame's
//!   references are kept; audio follows from that keyframe's decode time.
//! - An **encode** feeds its decoders from that keyframe (and a margin past the end, for frames
//!   decoded late), then keeps exactly the decoded frames inside the range, dropping frames that
//!   come sooner than its frame cap allows. Audio buffers across the range's edges are kept and
//!   clipped to the sample by the encoder, on a segment narrowed to the range
//!   ([`Cut::clipped_to`]).
//! - A buffer before its segment's start (what an edit list hides) is never kept, except the
//!   keyframe a decoder needs when the range starts before the first one shown.
//!
//! Owns the decisions. Attaching them to pads is the jobs'.

/// One second, in nanoseconds: how far past the range an encode keeps feeding its decoders.
const DECODE_MARGIN_NS: u64 = 1_000_000_000;

/// How far a keyframe's time may differ from the probe's rounded one, in nanoseconds.
const KEYFRAME_SLACK_NS: u64 = 1_000_000;

/// What to do with one buffer.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Verdict {
    Keep,
    Drop,
    /// The stream is done: this buffer and everything after it go.
    End,
}

/// One buffer's times, in running nanoseconds.
#[derive(Clone, Copy, Debug)]
pub(super) struct Times {
    pub(super) pts_ns: u64,
    /// Its decode time; its presentation time when the stream has none.
    pub(super) dts_ns: u64,
    pub(super) duration_ns: u64,
    pub(super) keyframe: bool,
    /// It comes before its segment's start: hidden, its times zero.
    pub(super) before_segment: bool,
}

/// Where a stream's kept part lies.
#[expect(
    clippy::struct_field_names,
    reason = "every field is a running time; the unit stays in each name"
)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Window {
    /// The keyframe at or before the range's start (its presentation time).
    pub(super) keyframe_ns: u64,
    /// That keyframe's decode time: where a copy's output begins.
    pub(super) keyframe_dts_ns: u64,
    /// The range's start.
    pub(super) start_ns: u64,
    /// The range's end; `None` keeps the rest.
    pub(super) end_ns: Option<u64>,
}

/// A stream's cut, as a copy or an encode makes it.
#[derive(Clone, Debug)]
pub(super) struct Cut {
    window: Window,
    video: bool,
    mode: Mode,
    /// A video stream has reached its first kept keyframe.
    started: bool,
    /// The last frame kept after decoding, for the frame cap.
    last_kept_ns: Option<u64>,
    /// The stream has ended: nothing after is kept.
    ended: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Mode {
    /// Compressed buffers into a copy's muxer.
    Copy,
    /// Compressed buffers into an encode's decoder.
    Feed,
    /// Decoded frames into an encoder, at most one per `min_gap_ns`.
    Exact { min_gap_ns: u64 },
    /// A stream nobody keeps.
    Drain,
}

impl Cut {
    /// A copy's cut of a stream.
    pub(super) const fn copy(window: Window, video: bool) -> Self {
        Self::new(window, video, Mode::Copy)
    }

    /// Every buffer before `end_ns`: the start of a file, as a check reads it.
    pub(super) const fn head(end_ns: u64) -> Self {
        let window = Window {
            keyframe_ns: 0,
            keyframe_dts_ns: 0,
            start_ns: 0,
            end_ns: Some(end_ns),
        };
        Self::new(window, false, Mode::Copy)
    }

    /// What an encode's decoder of a stream is fed.
    pub(super) const fn feed(window: Window, video: bool) -> Self {
        Self::new(window, video, Mode::Feed)
    }

    /// A stream nobody keeps: everything dropped, and its end once the range is well past, so
    /// the demuxer can stop.
    pub(super) const fn drained(window: Window) -> Self {
        Self::new(window, false, Mode::Drain)
    }

    /// The decoded frames an encode keeps, at least `min_gap_ns` apart (zero keeps every one).
    pub(super) const fn exact(window: Window, video: bool, min_gap_ns: u64) -> Self {
        Self::new(window, video, Mode::Exact { min_gap_ns })
    }

    const fn new(window: Window, video: bool, mode: Mode) -> Self {
        Self {
            window,
            video,
            mode,
            started: false,
            last_kept_ns: None,
            ended: false,
        }
    }

    /// What happens to a buffer with these times.
    pub(super) fn verdict(&mut self, times: Times) -> Verdict {
        if self.ended {
            return Verdict::End;
        }
        if times.before_segment {
            return self.hidden(times);
        }
        let verdict = match self.mode {
            Mode::Drain if self.past_margin(times.pts_ns) => Verdict::End,
            Mode::Drain => Verdict::Drop,
            Mode::Copy if self.video => self.copied_video(times),
            Mode::Copy => self.copied_audio(times),
            Mode::Feed if self.video => self.fed_video(times),
            Mode::Feed => self.fed_audio(times),
            Mode::Exact { min_gap_ns } => self.exact_frame(times, min_gap_ns),
        };
        self.ended = verdict == Verdict::End;
        verdict
    }

    /// The range an encoder clips audio to, as `(start, end)` running times: only an exact cut
    /// of audio narrows its segment.
    pub(super) const fn clipped_to(&self) -> Option<(u64, Option<u64>)> {
        match self.mode {
            Mode::Exact { .. } if !self.video => Some((self.window.start_ns, self.window.end_ns)),
            _ => None,
        }
    }

    /// A buffer an edit list hides: dropped, but a decoder whose range starts before the first
    /// keyframe shown is fed from the hidden one, so the frames it then shows decode.
    fn hidden(&mut self, times: Times) -> Verdict {
        let first_shown_is_after_start = self.window.keyframe_ns > self.window.start_ns;
        let feeding = self.mode == Mode::Feed && self.video && first_shown_is_after_start;
        if feeding && (times.keyframe || self.started) {
            self.started = true;
            return Verdict::Keep;
        }
        Verdict::Drop
    }

    /// Video starts at the keyframe and ends at the first frame, in decode order, shown at or
    /// after the range's end: every frame kept was decoded before it, so its references are
    /// kept, and no frame past the end is (an edit list would only hide it).
    fn copied_video(&mut self, times: Times) -> Verdict {
        if !self.started {
            if !self.at_keyframe(times) {
                return Verdict::Drop;
            }
            self.started = true;
        }
        match self.window.end_ns {
            Some(end) if times.pts_ns >= end => Verdict::End,
            _ => Verdict::Keep,
        }
    }

    /// Audio from the keyframe's decode time to the range's end.
    fn copied_audio(&self, times: Times) -> Verdict {
        if self.window.end_ns.is_some_and(|end| times.pts_ns >= end) {
            return Verdict::End;
        }
        if times.pts_ns < self.window.keyframe_dts_ns {
            return Verdict::Drop;
        }
        Verdict::Keep
    }

    /// The decoder gets every frame from the keyframe, and a margin past the end.
    fn fed_video(&mut self, times: Times) -> Verdict {
        if !self.started {
            if !self.at_keyframe(times) {
                return Verdict::Drop;
            }
            self.started = true;
        }
        if self.past_margin(times.dts_ns) {
            return Verdict::End;
        }
        Verdict::Keep
    }

    /// Audio packets ending after the start, up to a margin past the end.
    fn fed_audio(&self, times: Times) -> Verdict {
        if self.past_margin(times.pts_ns) {
            return Verdict::End;
        }
        if times.pts_ns.saturating_add(times.duration_ns) <= self.window.start_ns {
            return Verdict::Drop;
        }
        Verdict::Keep
    }

    /// Decoded frames inside the range, the cap's gap apart; audio buffers reaching into it.
    fn exact_frame(&mut self, times: Times, min_gap_ns: u64) -> Verdict {
        if self.window.end_ns.is_some_and(|end| times.pts_ns >= end) {
            return Verdict::End;
        }
        let reaches = if self.video {
            times.pts_ns
        } else {
            times
                .pts_ns
                .saturating_add(times.duration_ns)
                .saturating_sub(1)
        };
        if reaches < self.window.start_ns {
            return Verdict::Drop;
        }
        let too_soon = self
            .last_kept_ns
            .is_some_and(|last| times.pts_ns < last.saturating_add(min_gap_ns));
        if self.video && too_soon {
            return Verdict::Drop;
        }
        self.last_kept_ns = Some(times.pts_ns);
        Verdict::Keep
    }

    fn at_keyframe(&self, times: Times) -> bool {
        times.keyframe && times.pts_ns.saturating_add(KEYFRAME_SLACK_NS) >= self.window.keyframe_ns
    }

    fn past_margin(&self, time_ns: u64) -> bool {
        self.window
            .end_ns
            .is_some_and(|end| time_ns >= end.saturating_add(DECODE_MARGIN_NS))
    }
}

#[cfg(test)]
mod tests;
