//! Pins on the loopback server: whether the account may pin, what somebody else pins, and a change
//! that is held on its way. Every observation still travels through the real SDK boundary.

use std::sync::Arc;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_seed::failure,
};

#[uniffi::export]
impl FfiProductionProof {
    /// Gives the proof's account a role that may pin in every channel and does nothing else. An
    /// account that is signed in hears of it at once.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn let_account_pin(&self, server: FfiProofServer) -> Result<(), FfiError> {
        let account = self.registered_user(server).to_owned();
        self.with_server(server, move |server| async move {
            server.let_pin(&account).await.map_err(failure)
        })
        .await
    }

    /// Pins a message as the newest one, or takes its pin away, as somebody else would.
    ///
    /// # Errors
    /// Preserves fixture closure, task failure and the loopback server's refusal, which covers an
    /// unknown message, the most pins a channel takes and a pin that is not there.
    pub async fn set_pinned(
        &self,
        server: FfiProofServer,
        message_id: String,
        is_pinned: bool,
    ) -> Result<(), FfiError> {
        self.with_server(server, move |server| async move {
            server.pin(&message_id, is_pinned).await.map_err(failure)
        })
        .await
    }

    /// Holds the next request that pins this message before the loopback server has it.
    ///
    /// # Errors
    /// Returns an invalid channel index, fixture closure, task failure or barrier-installation
    /// failure.
    pub async fn hold_pin(
        &self,
        server: FfiProofServer,
        channel: u32,
        message_id: String,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let channel = self.seed(server).channel(channel)?;
        let hold = self
            .with_server(server, move |server| async move {
                let path = format!("/channels/{channel}/messages/{message_id}/pin");
                server
                    .hold_next_request("POST", &path)
                    .await
                    .map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }
}
