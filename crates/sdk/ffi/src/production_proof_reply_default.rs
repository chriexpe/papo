//! The account's setting "Mention when replying" on the loopback server: a change that is held on
//! its way, and one that is refused. The change itself travels through the real SDK boundary.

use std::sync::Arc;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_seed::failure,
};

/// Where a client saves everything that an account has set.
const SETTINGS_PATH: &str = "/users/settings";

#[uniffi::export]
impl FfiProductionProof {
    /// Holds the next change of an account's settings before the loopback server has it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or barrier-installation failure.
    pub async fn hold_settings_change(
        &self,
        server: FfiProofServer,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let hold = self
            .with_server(server, |server| async move {
                server
                    .hold_next_request("PUT", SETTINGS_PATH)
                    .await
                    .map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }

    /// Refuses the next change of an account's settings, which then stay as they are.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or one-shot response-script refusal.
    pub async fn refuse_next_settings_change(
        &self,
        server: FfiProofServer,
    ) -> Result<(), FfiError> {
        self.with_server(server, |server| async move {
            server
                .fail_next_rest("PUT", SETTINGS_PATH, 403)
                .await
                .map_err(failure)
        })
        .await
    }
}
