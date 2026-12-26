//! What is wrong with a call that goes on, read from its phase, its transport and its measured
//! quality, so that every place a client shows the call says the same. The words are the client's; a
//! call that is over is `ending.rs`'s.

use papo_sdk::{CallPhase, CallWarning, ConnectionQuality, MediaTransportState};

use super::ActiveCallView;

/// What is wrong with a call under way.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CallTrouble {
    /// Not connected yet.
    Connecting,
    /// Connected, then the connection dropped and is coming back.
    Reconnecting,
    /// Connected, but voice is likely breaking up or lagging.
    Weak,
}

impl CallTrouble {
    /// What is wrong with `active` now, the strongest first.
    #[must_use]
    pub fn of(active: &ActiveCallView) -> Option<Self> {
        if active.phase != CallPhase::Connected {
            Some(Self::Connecting)
        } else if active.transport == MediaTransportState::Disconnected
            || active.warnings.contains(&CallWarning::IceDisconnected)
        {
            Some(Self::Reconnecting)
        } else if active.connection_quality == Some(ConnectionQuality::Weak) {
            Some(Self::Weak)
        } else {
            None
        }
    }

    /// Something is under way, which a client shows by a ring that turns.
    #[must_use]
    pub fn is_under_way(self) -> bool {
        match self {
            Self::Connecting | Self::Reconnecting => true,
            Self::Weak => false,
        }
    }
}
