//! What a client says once a call is over or was refused, for foreign hosts. The reading is
//! `papo-sdk-ui`'s.

use crate::call_errors::{FfiCallEndReason, FfiCallError, FfiMediaLeaseError};
use papo_sdk_ui::{AfterCall, CallRetry, CallSetback, sdk};

/// What went wrong with a call.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCallSetback {
    /// The account may not join this call.
    CantJoin,
    /// The call is at its cap.
    Full,
    /// Joining failed on the way.
    Failed,
    /// The connection to the server went while in the call.
    Lost,
    /// The server removed the account from the call.
    Removed,
    /// What the account may do here became uncertain, so the call ended.
    AccessChanged,
    /// The room was closed or its channel deleted.
    Closed,
    /// The call ended for a reason this build doesn't know.
    Unexpected,
}

impl From<CallSetback> for FfiCallSetback {
    fn from(value: CallSetback) -> Self {
        match value {
            CallSetback::CantJoin => Self::CantJoin,
            CallSetback::Full => Self::Full,
            CallSetback::Failed => Self::Failed,
            CallSetback::Lost => Self::Lost,
            CallSetback::Removed => Self::Removed,
            CallSetback::AccessChanged => Self::AccessChanged,
            CallSetback::Closed => Self::Closed,
            CallSetback::Unexpected => Self::Unexpected,
        }
    }
}

/// The press that joins again after an ending.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCallRetry {
    /// After a join that didn't get in.
    TryAgain,
    /// After a call that the person was in.
    Rejoin,
}

impl From<CallRetry> for FfiCallRetry {
    fn from(value: CallRetry) -> Self {
        match value {
            CallRetry::TryAgain => Self::TryAgain,
            CallRetry::Rejoin => Self::Rejoin,
        }
    }
}

/// How a call that is over reads.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Record)]
pub struct FfiAfterCall {
    /// What went wrong; absent when the person left it.
    pub setback: Option<FfiCallSetback>,
    /// Something failed, rather than being refused or ended by someone.
    pub failed: bool,
    /// The retry that can help, to offer where joining is allowed.
    pub retry: Option<FfiCallRetry>,
}

impl From<AfterCall> for FfiAfterCall {
    fn from(value: AfterCall) -> Self {
        let setback = match value {
            AfterCall::Left => None,
            AfterCall::Setback(setback) => Some(setback),
        };
        Self {
            setback: setback.map(Into::into),
            failed: setback.is_some_and(CallSetback::failed),
            retry: value.retry().map(Into::into),
        }
    }
}

/// What to say about a call that ended for `reason`; absent when there is nothing to say, as after
/// moving to another call.
#[uniffi::export]
#[must_use]
pub fn after_call(reason: FfiCallEndReason) -> Option<FfiAfterCall> {
    let after = match sdk_reason(reason) {
        Some(reason) => AfterCall::of(reason),
        None => Some(AfterCall::Setback(CallSetback::Unexpected)),
    };
    after.map(Into::into)
}

/// As [`after_call`], for a join that was refused before any call started.
#[uniffi::export]
#[must_use]
pub fn after_refused_call(error: FfiCallError) -> Option<FfiAfterCall> {
    let setback = match sdk_error(error) {
        Some(error) => CallSetback::of_refusal(error),
        None => Some(CallSetback::Failed),
    };
    setback.map(|setback| AfterCall::Setback(setback).into())
}

/// Absent for a reason this binding does not know.
fn sdk_reason(reason: FfiCallEndReason) -> Option<sdk::CallEndReason> {
    Some(match reason {
        FfiCallEndReason::LocalLeave => sdk::CallEndReason::LocalLeave,
        FfiCallEndReason::Switched => sdk::CallEndReason::Switched,
        FfiCallEndReason::HostTerminated => sdk::CallEndReason::HostTerminated,
        FfiCallEndReason::ServerRemoved => sdk::CallEndReason::ServerRemoved,
        FfiCallEndReason::RoomClosed => sdk::CallEndReason::RoomClosed,
        FfiCallEndReason::Forbidden => sdk::CallEndReason::Forbidden,
        FfiCallEndReason::PermissionUnknown => sdk::CallEndReason::PermissionUnknown,
        FfiCallEndReason::RoomFull => sdk::CallEndReason::RoomFull,
        FfiCallEndReason::AlreadyInRoom => sdk::CallEndReason::AlreadyInRoom,
        FfiCallEndReason::RateLimited => sdk::CallEndReason::RateLimited,
        FfiCallEndReason::InvalidSdp => sdk::CallEndReason::InvalidSdp,
        FfiCallEndReason::CodecUnsupported => sdk::CallEndReason::CodecUnsupported,
        FfiCallEndReason::JoinTimeout => sdk::CallEndReason::JoinTimeout,
        FfiCallEndReason::IceFetchFailed => sdk::CallEndReason::IceFetchFailed,
        FfiCallEndReason::DeviceUnavailable => sdk::CallEndReason::DeviceUnavailable,
        FfiCallEndReason::NegotiationFailed => sdk::CallEndReason::NegotiationFailed,
        FfiCallEndReason::CommandOverflow => sdk::CallEndReason::CommandOverflow,
        FfiCallEndReason::ReleasePending => sdk::CallEndReason::ReleasePending,
        FfiCallEndReason::ConnectionLost => sdk::CallEndReason::ConnectionLost,
        FfiCallEndReason::LoggedOut => sdk::CallEndReason::LoggedOut,
        FfiCallEndReason::AccountRemoved => sdk::CallEndReason::AccountRemoved,
        FfiCallEndReason::Shutdown => sdk::CallEndReason::Shutdown,
        FfiCallEndReason::MediaCommandFailed { failure } => {
            sdk::CallEndReason::MediaCommandFailed(match failure {
                FfiMediaLeaseError::Closed => sdk::MediaLeaseError::Closed,
                FfiMediaLeaseError::Full => sdk::MediaLeaseError::Full,
                FfiMediaLeaseError::Unrecognized => return None,
            })
        }
        FfiCallEndReason::Unrecognized => return None,
    })
}

/// Absent for a refusal that the SDK did not give or that this binding does not know.
fn sdk_error(error: FfiCallError) -> Option<sdk::CallError> {
    Some(match error {
        FfiCallError::Busy => sdk::CallError::Busy,
        FfiCallError::Offline => sdk::CallError::Offline,
        FfiCallError::Forbidden => sdk::CallError::Forbidden,
        FfiCallError::PermissionUnknown => sdk::CallError::PermissionUnknown,
        FfiCallError::NotVoiceChannel => sdk::CallError::NotVoiceChannel,
        FfiCallError::MediaUnavailable => sdk::CallError::MediaUnavailable,
        FfiCallError::ReleasePending => sdk::CallError::ReleasePending,
        FfiCallError::Ended => sdk::CallError::Ended,
        FfiCallError::AccountNotFound => sdk::CallError::AccountNotFound,
        FfiCallError::Closed => sdk::CallError::Closed,
        FfiCallError::InvalidInput | FfiCallError::Unrecognized => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_left_call_offers_the_way_back_and_a_switched_one_says_nothing() {
        let left = after_call(FfiCallEndReason::LocalLeave).unwrap();
        assert_eq!((left.setback, left.failed), (None, false));
        assert_eq!(left.retry, Some(FfiCallRetry::Rejoin));
        assert_eq!(after_call(FfiCallEndReason::Switched), None);
    }

    #[test]
    fn a_failure_is_told_from_a_refusal() {
        let failed = after_call(FfiCallEndReason::JoinTimeout).unwrap();
        assert_eq!(failed.setback, Some(FfiCallSetback::Failed));
        assert!(failed.failed);
        let refused = after_refused_call(FfiCallError::Forbidden).unwrap();
        assert_eq!(refused.setback, Some(FfiCallSetback::CantJoin));
        assert_eq!((refused.failed, refused.retry), (false, None));
        assert_eq!(after_refused_call(FfiCallError::Closed), None);
    }

    #[test]
    fn a_reason_that_this_binding_does_not_know_is_said_all_the_same() {
        let after = after_call(FfiCallEndReason::Unrecognized).unwrap();
        assert_eq!(after.setback, Some(FfiCallSetback::Unexpected));
    }
}
