//! The editor's trim (`docs/design.md` §14.10, the audio editor): the SDK's trim rules
//! (`papo_sdk::trim_selection`) with the Start and End fields' text and the drag on the stage.
//!
//! Pure: every time lands on the file's grid, so what the handles and fields show is what is
//! sent. Playing and the waveform are the shell's.

use papo_sdk::TrimGrid;
pub(crate) use papo_sdk::trim_selection::{
    STAGE_STEP_US, TrimHandle as Handle, TrimSelection as Trim, format_trim_time as format_time,
    share_of,
};
use papo_sdk::trim_selection::{parse_trim_time as parse_time, time_at};
use rune::TextEdit;

/// The trim as the editor holds it: the handles, and the Start and End
/// fields' text while it is typed.
pub(crate) struct TrimEdit {
    pub(crate) trim: Trim,
    pub(crate) start: TextEdit,
    pub(crate) end: TextEdit,
    /// Playing: the shell's player runs inside the kept part.
    pub(crate) playing: bool,
    /// The handle a drag on the stage holds; none while it moves the playhead.
    pub(crate) held: Option<Handle>,
    /// The recording can be cut: handles, fields and Reset show. Without, it can only be
    /// listened to.
    pub(crate) adjustable: bool,
}

impl TrimEdit {
    pub(crate) fn new(trim: Trim) -> Self {
        let mut edit = Self {
            trim,
            start: TextEdit::new(""),
            end: TextEdit::new(""),
            playing: false,
            held: None,
            adjustable: true,
        };
        edit.show_kept();
        edit
    }

    /// A recording the SDK can't cut, `duration_ms` long as its player reads it: it plays, with
    /// a playhead, but has no handles.
    pub(crate) fn listening(duration_ms: u64) -> Option<Self> {
        let grid = TrimGrid::new(1_000, duration_ms, 1, 0)?;
        Some(Self {
            adjustable: false,
            ..Self::new(Trim::new(grid, None))
        })
    }

    /// The fields show the handles' times again.
    pub(crate) fn show_kept(&mut self) {
        self.show_kept_of(Handle::Start);
        self.show_kept_of(Handle::End);
    }

    /// `handle`'s field shows its time again; the other field keeps what is
    /// typed in it.
    fn show_kept_of(&mut self, handle: Handle) {
        let kept = self.trim.kept();
        match handle {
            Handle::Start => self.start = TextEdit::new(format_time(kept.start_us)),
            Handle::End => self.end = TextEdit::new(format_time(kept.end_us)),
        }
    }

    pub(crate) fn field_mut(&mut self, handle: Handle) -> &mut TextEdit {
        match handle {
            Handle::Start => &mut self.start,
            Handle::End => &mut self.end,
        }
    }

    /// The typed time of `handle`'s field goes to its handle; one that is
    /// not a time is put back. A field left as shown (tenths of a second)
    /// leaves its handle where it is, on its frame.
    pub(crate) fn commit(&mut self, handle: Handle) {
        let kept = self.trim.kept();
        let (typed, at_us) = match handle {
            Handle::Start => (&self.start.text, kept.start_us),
            Handle::End => (&self.end.text, kept.end_us),
        };
        if *typed != format_time(at_us)
            && let Some(typed_us) = parse_time(typed)
        {
            self.trim.set(handle, typed_us);
        }
        self.show_kept_of(handle);
    }

    /// A drag on the stage began at `share` of its width: on a handle (within
    /// `grab` of the width), it holds that handle; else it moves the playhead.
    pub(crate) fn press(&mut self, share: f32, grab: f32) {
        self.held = if self.adjustable {
            self.trim.handle_at(share, grab)
        } else {
            None
        };
        self.drag(share);
    }

    /// The drag is at `share` of the stage's width.
    pub(crate) fn drag(&mut self, share: f32) {
        let at_us = time_at(share, self.trim.duration_us());
        match self.held {
            Some(handle) => {
                self.trim.set(handle, at_us);
                self.show_kept();
            }
            None => self.trim.seek(at_us),
        }
    }

    pub(crate) fn release(&mut self) {
        self.held = None;
    }
}

#[cfg(test)]
mod tests;
