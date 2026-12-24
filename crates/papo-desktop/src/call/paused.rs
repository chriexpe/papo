//! Which of a person's videos the server stopped sending you because they don't fit your
//! connection (`docs/design.md` §17.2), as the SDK says it of each video route. Their camera or
//! share is still on, and its picture comes back by itself.
//!
//! Owns the fact; saying it over a picture is `call_stage::paused`'s.

use papo_sdk::VideoKind;
use papo_sdk_ui::ParticipantVideoBinding;

use super::shown::Person;

/// A person's paused videos.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct PausedVideos {
    camera: bool,
    screen: bool,
}

impl PausedVideos {
    /// The paused ones of `tracks`, the videos you receive from one person.
    pub(crate) fn of(tracks: &[ParticipantVideoBinding]) -> Self {
        let paused = |kind| {
            tracks
                .iter()
                .any(|track| track.kind == kind && track.paused)
        };
        Self {
            camera: paused(VideoKind::Camera),
            screen: paused(VideoKind::Screen),
        }
    }
}

impl Person {
    /// Whether their `kind` is on but paused for your connection. One turned off isn't paused,
    /// even while the server still lists its route.
    pub(crate) fn video_paused(&self, kind: VideoKind) -> bool {
        match kind {
            VideoKind::Camera => self.camera && self.paused.camera,
            VideoKind::Screen => self.sharing && self.paused.screen,
        }
    }
}
