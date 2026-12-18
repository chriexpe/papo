//! Maps the speaker's final mixer position back to one player's media time.
//! The mixer runs through pauses, so one segment can contain several runs.

use gstreamer::ClockTime;

/// A continuous run of samples. The two clocks advance together within it.
struct Run {
    first: ClockTime,
    media_end: ClockTime,
    mixer_end: ClockTime,
}

#[derive(Default)]
pub(super) struct Timeline {
    runs: Vec<Run>,
}

impl Timeline {
    /// A seek invalidates all positions from the previous segment.
    pub(super) fn clear(&mut self) {
        self.runs.clear();
    }

    /// Keep the previous run across a short pause until the speaker has
    /// passed it. Steady playback updates a single entry in place.
    pub(super) fn record(
        &mut self,
        at: ClockTime,
        duration: ClockTime,
        mixer_end: ClockTime,
        new_run: bool,
        played_before: ClockTime,
    ) {
        let media_end = at.saturating_add(duration);
        if !new_run && let Some(last) = self.runs.last_mut() {
            last.media_end = media_end;
            last.mixer_end = mixer_end;
            return;
        }
        self.runs.retain(|run| run.mixer_end > played_before);
        self.runs.push(Run {
            first: at,
            media_end,
            mixer_end,
        });
    }

    /// Clamp to the first submitted sample after a seek and the last one
    /// before a pause, even if the speaker stopped in silence.
    pub(super) fn position(&self, stopped_at: ClockTime) -> Option<ClockTime> {
        let run = self
            .runs
            .iter()
            .find(|run| run.mixer_end >= stopped_at)
            .or_else(|| self.runs.last())?;
        let queued = run.mixer_end.saturating_sub(stopped_at);
        Some(run.media_end.saturating_sub(queued).max(run.first))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn ms(value: u64) -> ClockTime {
        ClockTime::from_mseconds(value)
    }

    #[test]
    fn the_speaker_cut_never_replays_before_a_seek_or_skips_beyond_a_pause() {
        let mut timeline = Timeline::default();
        timeline.record(ms(30_000), ms(600), ms(1_000), true, ms(0));
        assert_eq!(timeline.position(ms(350)), Some(ms(30_000)));
        assert_eq!(timeline.position(ms(900)), Some(ms(30_500)));
        assert_eq!(timeline.position(ms(1_500)), Some(ms(30_600)));
        timeline.clear();
        assert_eq!(timeline.position(ms(900)), None);
    }

    #[test]
    fn leaving_just_after_resume_can_still_cut_inside_the_previous_run() {
        let mut timeline = Timeline::default();
        timeline.record(ms(0), ms(960), ms(1_100), true, ms(0));
        timeline.record(ms(960), ms(40), ms(1_140), false, ms(800));
        timeline.record(ms(1_000), ms(40), ms(1_240), true, ms(900));
        assert_eq!(timeline.position(ms(1_040)), Some(ms(900)));
        assert_eq!(timeline.position(ms(1_180)), Some(ms(1_000)));
        assert_eq!(timeline.position(ms(1_220)), Some(ms(1_020)));
    }
}
