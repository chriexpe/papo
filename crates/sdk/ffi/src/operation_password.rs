//! Translation of the shared desktop-derived password-change flow and the backend's rule for a new
//! password; no native sequencing policy.

use crate::{
    operation_result::{FfiOperationError, FfiOperationResult, FfiOperationValue},
    operations::FfiOperations,
};
use papo_sdk_ui::sdk::{ChangePasswordRequest, operations::password};

/// Whether `password` meets the backend's rule for a new password (at least eight characters, an
/// uppercase letter and a symbol). [`FfiOperations::change_password`] refuses a password that
/// fails it, and the backend refuses one at sign-up, so a form waits for it instead of failing.
#[uniffi::export]
#[must_use]
pub fn new_password_rules_met(password: &str) -> bool {
    password::password_rules_met(password)
}

#[uniffi::export]
impl FfiOperations {
    /// Validates, prepares this account's reset, then changes its password. The original native
    /// form owns its secret text; the SDK retains neither password nor an automatic retry.
    /// # Errors
    /// Preserves pre-dispatch validation, definite rejection and uncertain mutation outcomes.
    pub async fn change_password(
        &self,
        password: String,
    ) -> Result<FfiOperationResult, FfiOperationError> {
        Ok(self.ack(
            self.inner
                .change_password(ChangePasswordRequest { password })
                .await?,
            |value| FfiOperationValue::Generic {
                value: value.into(),
            },
        ))
    }
}
