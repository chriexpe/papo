//! A recording's trim as an editor holds it (`docs` §14.10, "A recording's trim"): the kept part
//! between two handles that never cross and keep half a second between them, the playhead, and
//! the times typed into Start and End. Every time lands on the file's grid
//! ([`TrimGrid::snap`]), so what an editor shows is what is sent.
//!
//! Owns the trim's rules, shared by every client's editor. Drawing, playing and the waveform are
//! the clients'.

use crate::{TrimGrid, TrimRange};

/// The least the handles keep apart, in microseconds.
pub const MIN_KEPT_US: u64 = 500_000;

/// A stage's plain step (an arrow key), in microseconds; a fine step is one frame
/// ([`TrimSelection::fine_step_us`]).
pub const STAGE_STEP_US: u64 = 1_000_000;

/// A handle's plain step, in microseconds (a frame when frames are longer).
pub const HANDLE_STEP_US: u64 = 100_000;

/// Which handle.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrimHandle {
    /// Where the kept part starts.
    Start,
    /// Where it ends.
    End,
}

/// One recording's trim.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct TrimSelection {
    grid: TrimGrid,
    /// The kept part, snapped.
    kept: TrimRange,
    /// Where playing starts and the time above the playhead, in microseconds.
    playhead_us: u64,
}

impl TrimSelection {
    /// The whole recording kept, or `opened` (an earlier Save) snapped. A stored range is taken
    /// through the handles, so one from another client that keeps too little, or ends before it
    /// starts, is widened as a drag would be.
    #[must_use]
    pub fn new(grid: TrimGrid, opened: Option<TrimRange>) -> Self {
        let whole = TrimRange {
            start_us: 0,
            end_us: grid.duration_us(),
        };
        let mut trim = Self {
            grid,
            kept: whole,
            playhead_us: 0,
        };
        if let Some(range) = opened.filter(|range| range.start_us < range.end_us) {
            trim.set(TrimHandle::End, range.end_us);
            trim.set(TrimHandle::Start, range.start_us);
            trim.set(TrimHandle::End, range.end_us);
        }
        trim.playhead_us = trim.kept.start_us;
        trim
    }

    /// The grid it cuts on.
    #[must_use]
    pub const fn grid(&self) -> TrimGrid {
        self.grid
    }

    /// The recording's length, in microseconds.
    #[must_use]
    pub fn duration_us(&self) -> u64 {
        self.grid.duration_us()
    }

    /// The kept part.
    #[must_use]
    pub const fn kept(&self) -> TrimRange {
        self.kept
    }

    /// The kept length, in microseconds.
    #[must_use]
    pub const fn kept_us(&self) -> u64 {
        self.kept.end_us - self.kept.start_us
    }

    /// Where the playhead is, in microseconds.
    #[must_use]
    pub const fn playhead_us(&self) -> u64 {
        self.playhead_us
    }

    /// What Save keeps: none when the whole recording is kept.
    #[must_use]
    pub fn saved(&self) -> Option<TrimRange> {
        (self.kept.start_us > 0 || self.kept.end_us < self.duration_us()).then_some(self.kept)
    }

    /// A fine step: one frame, at least a millisecond.
    #[must_use]
    pub fn fine_step_us(&self) -> u64 {
        self.grid.frame_us().max(1_000)
    }

    /// A handle's plain step: 0.1 s, or a frame when frames are longer.
    #[must_use]
    pub fn handle_step_us(&self) -> u64 {
        HANDLE_STEP_US.max(self.grid.frame_us())
    }

    /// Moves `handle` to `at_us` (snapped), keeping at least [`MIN_KEPT_US`] (or the whole
    /// recording, when it is shorter) between the handles.
    pub fn set(&mut self, handle: TrimHandle, at_us: u64) {
        let duration = self.duration_us();
        let least = MIN_KEPT_US.min(duration);
        let range = match handle {
            TrimHandle::Start => TrimRange {
                start_us: at_us.min(self.kept.end_us.saturating_sub(least)),
                end_us: self.kept.end_us,
            },
            TrimHandle::End => TrimRange {
                start_us: self.kept.start_us,
                end_us: at_us.max(self.kept.start_us + least).min(duration),
            },
        };
        if let Some(snapped) = self.grid.snap(range) {
            self.kept = snapped;
        }
    }

    /// Moves `handle` by `step_us`, back when `back`.
    pub fn nudge(&mut self, handle: TrimHandle, step_us: u64, back: bool) {
        let from = match handle {
            TrimHandle::Start => self.kept.start_us,
            TrimHandle::End => self.kept.end_us,
        };
        let to = if back {
            from.saturating_sub(step_us)
        } else {
            from.saturating_add(step_us)
        };
        self.set(handle, to);
    }

    /// Moves the playhead to `at_us`, within the recording.
    pub fn seek(&mut self, at_us: u64) {
        self.playhead_us = at_us.min(self.duration_us());
    }

    /// Where Play starts: the playhead, or the start handle when the playhead is outside the
    /// kept part.
    #[must_use]
    pub fn play_from_us(&self) -> u64 {
        if (self.kept.start_us..self.kept.end_us).contains(&self.playhead_us) {
            self.playhead_us
        } else {
            self.kept.start_us
        }
    }

    /// Where a player is at `grid_us`, in its own milliseconds: an Opus recording's player
    /// shows its first sample at the stream's origin ([`TrimGrid::start_us`]).
    #[must_use]
    pub fn player_ms(&self, grid_us: u64) -> u64 {
        (grid_us + self.grid.start_us()) / 1000
    }

    /// The grid time of a player's `position_ms`.
    #[must_use]
    pub fn grid_us_at(&self, position_ms: u64) -> u64 {
        (position_ms * 1000).saturating_sub(self.grid.start_us())
    }

    /// The whole recording kept again.
    pub fn reset(&mut self) {
        *self = Self::new(self.grid, None);
    }

    /// The handle a press at `share` of the stage's width takes, when it falls within `grab` of
    /// one (the nearer wins); none moves the playhead.
    #[must_use]
    pub fn handle_at(&self, share: f32, grab: f32) -> Option<TrimHandle> {
        let duration = self.duration_us();
        let start = share_of(self.kept.start_us, duration);
        let end = share_of(self.kept.end_us, duration);
        if (share - start).abs() <= grab && (share - start).abs() <= (share - end).abs() {
            Some(TrimHandle::Start)
        } else if (share - end).abs() <= grab {
            Some(TrimHandle::End)
        } else {
            None
        }
    }
}

/// Where `at_us` falls in `duration_us`, 0 to 1: a place on a stage.
#[must_use]
pub fn share_of(at_us: u64, duration_us: u64) -> f32 {
    #[expect(
        clippy::cast_possible_truncation,
        clippy::cast_precision_loss,
        reason = "a place on screen; a microsecond's precision is not seen"
    )]
    let share = (at_us as f64 / duration_us.max(1) as f64) as f32;
    share.clamp(0.0, 1.0)
}

/// The time at `share` (0 to 1) of `duration_us`.
#[must_use]
pub fn time_at(share: f32, duration_us: u64) -> u64 {
    let share = f64::from(share.clamp(0.0, 1.0));
    #[expect(
        clippy::cast_possible_truncation,
        clippy::cast_sign_loss,
        clippy::cast_precision_loss,
        reason = "a share of a length in microseconds, within it"
    )]
    let at = (share * duration_us as f64).round() as u64;
    at.min(duration_us)
}

/// A typed time: seconds ("1.2", "1,2", "75"), or minutes and seconds ("0:01.2", "1:15"), in
/// microseconds. `None` for anything else.
#[must_use]
pub fn parse_trim_time(typed: &str) -> Option<u64> {
    // A decimal comma ("1,2") is a point.
    let typed = typed.trim().replace(',', ".");
    let typed = typed.as_str();
    let (minutes, seconds) = match typed.split_once(':') {
        Some((minutes, seconds)) => (minutes.parse::<u64>().ok()?, seconds),
        None => (0, typed),
    };
    let (whole, fraction) = seconds.split_once('.').unwrap_or((seconds, ""));
    if whole.is_empty() && fraction.is_empty() {
        return None;
    }
    let whole: u64 = if whole.is_empty() {
        0
    } else {
        whole.parse().ok()?
    };
    if fraction.len() > 6 || !fraction.bytes().all(|byte| byte.is_ascii_digit()) {
        return None;
    }
    let fraction_us = format!("{fraction:0<6}").parse::<u64>().ok()?;
    minutes
        .checked_mul(60)?
        .checked_add(whole)?
        .checked_mul(1_000_000)?
        .checked_add(fraction_us)
}

/// A time as fields and playheads show it: "0:01.2", tenths of a second.
#[must_use]
pub fn format_trim_time(us: u64) -> String {
    let tenths = us / 100_000;
    let (minutes, tenths) = (tenths / 600, tenths % 600);
    format!("{minutes}:{:02}.{}", tenths / 10, tenths % 10)
}

#[cfg(test)]
mod tests;
