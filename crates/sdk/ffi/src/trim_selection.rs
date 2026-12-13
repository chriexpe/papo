//! The SDK's trim rules for a foreign editor (`sdk::trim_selection`): handles that never cross,
//! times snapped to the file's grid, the playhead and typed times. One object per editor; its
//! state stays native so foreign code never approximates a snap.

use crate::attachment_edit::FfiTrimRange;
use crate::attachment_inspection::FfiTrimGrid;
use papo_sdk_ui::sdk;
use papo_sdk_ui::sdk::trim_selection::{TrimHandle, TrimSelection};
use std::sync::{Arc, Mutex, PoisonError};

/// Which handle.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiTrimHandle {
    /// Where the kept part starts.
    Start,
    /// Where it ends.
    End,
}

impl From<FfiTrimHandle> for TrimHandle {
    fn from(value: FfiTrimHandle) -> Self {
        match value {
            FfiTrimHandle::Start => Self::Start,
            FfiTrimHandle::End => Self::End,
        }
    }
}

impl From<TrimHandle> for FfiTrimHandle {
    fn from(value: TrimHandle) -> Self {
        match value {
            TrimHandle::Start => Self::Start,
            TrimHandle::End => Self::End,
        }
    }
}

/// One recording's trim in an editor.
#[derive(uniffi::Object)]
pub struct FfiTrimSelection {
    inner: Mutex<TrimSelection>,
}

impl FfiTrimSelection {
    fn read<T>(&self, read: impl FnOnce(&TrimSelection) -> T) -> T {
        read(&self.inner.lock().unwrap_or_else(PoisonError::into_inner))
    }

    fn write(&self, write: impl FnOnce(&mut TrimSelection)) {
        write(&mut self.inner.lock().unwrap_or_else(PoisonError::into_inner));
    }
}

#[uniffi::export]
impl FfiTrimSelection {
    /// The whole recording on `grid` kept, or `opened` (an earlier Save) snapped and widened to
    /// what the handles allow.
    #[uniffi::constructor]
    #[must_use]
    pub fn new(grid: &Arc<FfiTrimGrid>, opened: Option<FfiTrimRange>) -> Arc<Self> {
        Arc::new(Self {
            inner: Mutex::new(TrimSelection::new(grid.inner, opened.map(Into::into))),
        })
    }

    /// The recording's length, in microseconds.
    #[must_use]
    pub fn duration_us(&self) -> u64 {
        self.read(TrimSelection::duration_us)
    }

    /// The kept part.
    #[must_use]
    pub fn kept(&self) -> FfiTrimRange {
        self.read(|trim| trim.kept().into())
    }

    /// Where the playhead is, in microseconds.
    #[must_use]
    pub fn playhead_us(&self) -> u64 {
        self.read(TrimSelection::playhead_us)
    }

    /// What Save keeps: none when the whole recording is kept.
    #[must_use]
    pub fn saved(&self) -> Option<FfiTrimRange> {
        self.read(|trim| trim.saved().map(Into::into))
    }

    /// One frame, at least a millisecond, in microseconds.
    #[must_use]
    pub fn fine_step_us(&self) -> u64 {
        self.read(TrimSelection::fine_step_us)
    }

    /// A handle's plain step, in microseconds.
    #[must_use]
    pub fn handle_step_us(&self) -> u64 {
        self.read(TrimSelection::handle_step_us)
    }

    /// Moves `handle` to `at_us`, snapped, keeping the least the handles keep apart.
    pub fn set(&self, handle: FfiTrimHandle, at_us: u64) {
        self.write(|trim| trim.set(handle.into(), at_us));
    }

    /// Moves `handle` by `step_us`, back when `back`.
    pub fn nudge(&self, handle: FfiTrimHandle, step_us: u64, back: bool) {
        self.write(|trim| trim.nudge(handle.into(), step_us, back));
    }

    /// Moves the playhead to `at_us`, within the recording.
    pub fn seek(&self, at_us: u64) {
        self.write(|trim| trim.seek(at_us));
    }

    /// Where Play starts: the playhead inside the kept part, else its start.
    #[must_use]
    pub fn play_from_us(&self) -> u64 {
        self.read(TrimSelection::play_from_us)
    }

    /// A player's position, in its own milliseconds, for grid time `grid_us`.
    #[must_use]
    pub fn player_ms(&self, grid_us: u64) -> u64 {
        self.read(|trim| trim.player_ms(grid_us))
    }

    /// The grid time of a player's `position_ms`.
    #[must_use]
    pub fn grid_us_at(&self, position_ms: u64) -> u64 {
        self.read(|trim| trim.grid_us_at(position_ms))
    }

    /// The whole recording kept again.
    pub fn reset(&self) {
        self.write(TrimSelection::reset);
    }

    /// The handle a press at `share` (0 to 1) of the stage takes within `grab` of it, the nearer
    /// winning; none moves the playhead.
    #[must_use]
    pub fn handle_at(&self, share: f32, grab: f32) -> Option<FfiTrimHandle> {
        self.read(|trim| trim.handle_at(share, grab).map(Into::into))
    }

    /// Where `at_us` falls on the stage, 0 to 1.
    #[must_use]
    pub fn share_of(&self, at_us: u64) -> f32 {
        self.read(|trim| sdk::trim_selection::share_of(at_us, trim.duration_us()))
    }

    /// The time at `share` (0 to 1) of the stage, in microseconds.
    #[must_use]
    pub fn time_at(&self, share: f32) -> u64 {
        self.read(|trim| sdk::trim_selection::time_at(share, trim.duration_us()))
    }
}

/// A typed time ("1.2", "1,2", "0:01.2") in microseconds; none for anything else.
#[uniffi::export]
#[must_use]
pub fn parse_trim_time(typed: &str) -> Option<u64> {
    sdk::trim_selection::parse_trim_time(typed)
}

/// A time as editors show it: "0:01.2".
#[uniffi::export]
#[must_use]
pub fn format_trim_time(us: u64) -> String {
    sdk::trim_selection::format_trim_time(us)
}
