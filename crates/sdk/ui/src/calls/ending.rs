//! What a client says when a call is over or did not hold: the SDK's retained ending of the client's
//! last call, or its refusal of a Join before any call started, read into what went wrong and which
//! retry helps.
//!
//! Owns only the reading of the SDK's reasons, by reason alone: the call's own ending is never
//! rebuilt from UI events. The words are each client's, and so is whether a retry is offered at all,
//! from the live voice access (a retry shows exactly where Join would).

use papo_sdk::{CallEndReason, CallError};

/// What went wrong with a call.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CallSetback {
    /// The account may not join this call.
    CantJoin,
    /// The call is at its cap.
    Full,
    /// Joining failed on the way.
    Failed,
    /// The connection to the server went while in the call.
    Lost,
    /// The server removed you from the call.
    Removed,
    /// What the account may do here became uncertain, so the call ended.
    AccessChanged,
    /// The room was closed or its channel deleted.
    Closed,
    /// The call ended for a reason this build doesn't know.
    Unexpected,
}

/// How a call that is over reads.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AfterCall {
    /// The person left it. Said until they move on.
    Left,
    /// It didn't hold.
    Setback(CallSetback),
}

/// The press that joins again after an ending.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CallRetry {
    /// After a Join that didn't get in.
    TryAgain,
    /// After a call that the person was in.
    Rejoin,
}

impl CallSetback {
    /// The setback a call that ended for `reason` leaves, if it says one.
    #[must_use]
    pub fn of_ending(reason: CallEndReason) -> Option<CallSetback> {
        match reason {
            CallEndReason::Forbidden => Some(CallSetback::CantJoin),
            CallEndReason::RoomFull => Some(CallSetback::Full),
            CallEndReason::JoinTimeout
            | CallEndReason::IceFetchFailed
            | CallEndReason::DeviceUnavailable
            | CallEndReason::NegotiationFailed
            | CallEndReason::InvalidSdp
            | CallEndReason::CodecUnsupported
            | CallEndReason::RateLimited
            | CallEndReason::AlreadyInRoom
            | CallEndReason::CommandOverflow
            | CallEndReason::MediaCommandFailed(_)
            | CallEndReason::ReleasePending => Some(CallSetback::Failed),
            CallEndReason::ConnectionLost => Some(CallSetback::Lost),
            CallEndReason::ServerRemoved => Some(CallSetback::Removed),
            CallEndReason::PermissionUnknown => Some(CallSetback::AccessChanged),
            CallEndReason::RoomClosed => Some(CallSetback::Closed),
            // Nothing to say after leaving on purpose, moving to another call, or the host, the
            // app or the account going.
            CallEndReason::LocalLeave
            | CallEndReason::Switched
            | CallEndReason::HostTerminated
            | CallEndReason::LoggedOut
            | CallEndReason::AccountRemoved
            | CallEndReason::Shutdown => None,
            // A reason this build doesn't know is a failure all the same: said, never dropped.
            _ => Some(CallSetback::Unexpected),
        }
    }

    /// The setback a Join the SDK refused before starting a call leaves, if any.
    #[must_use]
    pub fn of_refusal(error: CallError) -> Option<CallSetback> {
        match error {
            CallError::Forbidden => Some(CallSetback::CantJoin),
            // The app is closing: nothing to say.
            CallError::Closed => None,
            _ => Some(CallSetback::Failed),
        }
    }

    /// Something failed, rather than being refused or ended by someone: a client shows it as an
    /// error.
    #[must_use]
    pub fn failed(self) -> bool {
        matches!(
            self,
            CallSetback::Failed | CallSetback::Lost | CallSetback::Unexpected
        )
    }

    /// The retry this setback offers where joining is allowed: none where trying again can't
    /// help (refused, removed, closed).
    #[must_use]
    pub fn retry(self) -> Option<CallRetry> {
        match self {
            CallSetback::Failed | CallSetback::Full => Some(CallRetry::TryAgain),
            CallSetback::Lost | CallSetback::AccessChanged | CallSetback::Unexpected => {
                Some(CallRetry::Rejoin)
            }
            CallSetback::CantJoin | CallSetback::Removed | CallSetback::Closed => None,
        }
    }
}

impl AfterCall {
    /// How a call that ended for `reason` reads, if it says anything.
    #[must_use]
    pub fn of(reason: CallEndReason) -> Option<AfterCall> {
        match reason {
            CallEndReason::LocalLeave => Some(AfterCall::Left),
            reason => CallSetback::of_ending(reason).map(AfterCall::Setback),
        }
    }

    /// The retry it offers where joining is allowed.
    #[must_use]
    pub fn retry(self) -> Option<CallRetry> {
        match self {
            AfterCall::Left => Some(CallRetry::Rejoin),
            AfterCall::Setback(setback) => setback.retry(),
        }
    }
}
