//! Retain the last reported playhead for release and retry. A position query
//! begun before a seek must never overwrite its target.

use super::{PlayerState, PlayerStatus, Shared};

impl Shared {
    pub(super) fn can_sample(&self) -> bool {
        matches!(self.state, PlayerState::Playing | PlayerState::Paused) && !self.seeking
    }

    pub(super) fn record_position(&mut self, seq: u64, sample_ms: Option<u64>) {
        if seq == self.seek_seq
            && self.can_sample()
            && let Some(position_ms) = sample_ms
        {
            self.position_ms = position_ms;
        }
    }

    pub(super) fn status(&self) -> PlayerStatus {
        PlayerStatus {
            state: self.state,
            position_ms: self.position_ms,
            duration_ms: self.duration_ms,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::playback::PlaybackFailure;

    #[test]
    fn failure_retains_the_last_live_position_and_late_samples_cannot_undo_a_seek() {
        let mut shared = Shared {
            state: PlayerState::Playing,
            duration_ms: Some(270_000),
            position_ms: 0,
            seek_seq: 0,
            seeking: false,
            pipeline: None,
        };
        shared.record_position(0, Some(41_000));
        shared.state = PlayerState::Failed(PlaybackFailure::Broken);
        shared.record_position(0, Some(0));
        assert_eq!(shared.status().position_ms, 41_000);

        shared.state = PlayerState::Paused;
        shared.seek_seq = 1;
        shared.position_ms = 65_000;
        shared.record_position(0, Some(42_000));
        assert_eq!(shared.status().position_ms, 65_000);
    }
}
