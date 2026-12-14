//! Sanitized media failures with preserved transport, storage and lifecycle causes.
use crate::error::{FfiError, FfiRequestFailure};
use papo_sdk_ui::sdk;

/// Why an account-scoped encoded representation could not be read.
#[derive(Clone, Debug, PartialEq, Eq, thiserror::Error, uniffi::Error)]
pub enum FfiMediaError {
    #[error("media unavailable")]
    /// No authorized cached or remote representation is available.
    Unavailable,
    #[error("invalid media data")]
    /// The returned bytes or representation metadata are invalid.
    InvalidData,
    #[error("media too large")]
    /// The requested representation exceeds its SDK size limit.
    TooLarge,
    #[error("media filesystem operation failed")]
    /// A media cache filesystem operation failed.
    Filesystem,
    #[error("media task stopped")]
    /// The owning SDK task stopped before reading completed.
    TaskStopped,
    #[error("invalid backend media identifier")]
    /// The backend media identifier is invalid.
    InvalidMediaId,
    #[error("invalid media range")]
    /// The requested encoded byte range is invalid.
    InvalidRange,
    #[error("media request failed")]
    /// The authorized media network request failed.
    Request {
        /// Sanitized typed transport failure.
        reason: FfiRequestFailure,
    },
    #[error("media storage failed")]
    /// The SDK could not read or update media storage metadata.
    Storage {
        /// Original typed storage, session or boundary failure.
        reason: FfiError,
    },
    #[error("media session failed")]
    /// The exact account session can no longer authorize this read.
    Session {
        /// Original typed storage, session or boundary failure.
        reason: FfiError,
    },
    #[error("media boundary capability unavailable")]
    /// The foreign capability was released or the read arguments are invalid.
    Boundary {
        /// Original typed storage, session or boundary failure.
        reason: FfiError,
    },
    #[error("unrecognized media failure")]
    /// A future SDK value that this binding cannot interpret.
    Unrecognized,
}
impl From<FfiError> for FfiMediaError {
    fn from(cause: FfiError) -> Self {
        Self::Boundary { reason: cause }
    }
}
impl From<sdk::MediaError> for FfiMediaError {
    fn from(value: sdk::MediaError) -> Self {
        match value {
            sdk::MediaError::Unavailable => Self::Unavailable,
            sdk::MediaError::InvalidData => Self::InvalidData,
            sdk::MediaError::TooLarge => Self::TooLarge,
            sdk::MediaError::Filesystem => Self::Filesystem,
            sdk::MediaError::TaskStopped => Self::TaskStopped,
            sdk::MediaError::Transport(reason) => match reason {
                sdk::ApiMediaError::InvalidMediaId => Self::InvalidMediaId,
                sdk::ApiMediaError::InvalidRange => Self::InvalidRange,
                sdk::ApiMediaError::TooLarge => Self::TooLarge,
                sdk::ApiMediaError::Api(reason) => Self::Request {
                    reason: reason.into(),
                },
                _ => Self::Unrecognized,
            },
            sdk::MediaError::Storage(cause) => Self::Storage {
                reason: sdk::StorageError::from(cause).into(),
            },
            sdk::MediaError::Session(cause) => Self::Session {
                reason: cause.as_ref().into(),
            },
            _ => Self::Unrecognized,
        }
    }
}

#[uniffi::export]
impl FfiMediaError {
    /// Whether asking again cannot help, so a client offers no Retry: the server refused this
    /// media or no longer has it (HTTP 403, 404 or 410, which a relay also answers when the site
    /// it relays refuses for good), or it is past the size the SDK reads. The SDK's own rule
    /// (`MediaError::is_permanent`), read from this binding's shape.
    #[must_use]
    pub fn is_permanent(&self) -> bool {
        match self {
            Self::TooLarge => true,
            Self::Request {
                reason:
                    FfiRequestFailure::Http { status } | FfiRequestFailure::Problem { status, .. },
            } => matches!(status, 403 | 404 | 410),
            _ => false,
        }
    }
}

#[cfg(test)]
mod tests {
    //! The binding's permanence is the SDK's, for every shape a media failure takes.
    use super::FfiMediaError;
    use papo_sdk_ui::sdk;

    fn agrees(error: sdk::MediaError) {
        let permanent = error.is_permanent();
        let ffi = FfiMediaError::from(error);
        assert_eq!(ffi.is_permanent(), permanent, "{ffi:?}");
    }

    fn api(error: sdk::ApiError) -> sdk::MediaError {
        sdk::MediaError::Transport(sdk::ApiMediaError::Api(error))
    }

    #[test]
    fn every_status_is_as_permanent_as_the_sdk_says() {
        for status in 400..=599 {
            agrees(api(sdk::ApiError::Http { status }));
            let problem = serde_json::from_value(serde_json::json!({
                "type": "about:blank", "title": "Synthetic", "status": status
            }))
            .expect("a problem document");
            agrees(api(sdk::ApiError::Problem { status, problem }));
        }
    }

    #[test]
    fn size_refusals_are_permanent_and_other_failures_are_not() {
        for error in [
            sdk::MediaError::TooLarge,
            sdk::MediaError::Transport(sdk::ApiMediaError::TooLarge),
            sdk::MediaError::Unavailable,
            sdk::MediaError::InvalidData,
            sdk::MediaError::Filesystem,
            sdk::MediaError::TaskStopped,
            api(sdk::ApiError::Transport),
            api(sdk::ApiError::Decode),
        ] {
            agrees(error);
        }
        assert!(FfiMediaError::TooLarge.is_permanent());
        assert!(!FfiMediaError::Unavailable.is_permanent());
    }
}
