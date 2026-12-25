//! What happens on the loopback server when the account changes its own profile: whether everyone
//! hears of it, and a server that answers late or not at all. Every observation still travels
//! through the real SDK boundary.

use std::sync::Arc;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_seed::failure,
};

/// What one request changes of the account's own profile.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiProofProfilePart {
    /// The nickname, status message, description and typing phrase, which are sent together.
    Words,
    /// Whether the person is available, away or busy.
    Presence,
    /// Their picture.
    Photo,
    /// The wide picture behind it.
    Banner,
}

#[uniffi::export]
impl FfiProductionProof {
    /// From now on everyone hears of a profile that its person changed, that person's own client
    /// included, and a new photo or banner is served, all as on the backend. Until then the loopback
    /// server takes such a change in silence. It also leaves out the texts that a profile never had,
    /// and without knowing them the SDK does not change one alone.
    ///
    /// # Errors
    /// Returns fixture closure or failure to execute the task.
    pub async fn announce_profiles(&self, server: FfiProofServer) -> Result<(), FfiError> {
        self.with_server(server, |server| async move {
            server.announce_profiles().await;
            Ok(())
        })
        .await
    }

    /// Holds the next change of this part before the loopback server has it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or inability to install the barrier.
    pub async fn hold_profile_change(
        &self,
        server: FfiProofServer,
        part: FfiProofProfilePart,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let path = self.own_profile_path(server, part);
        let hold = self
            .with_server(server, move |server| async move {
                server
                    .hold_next_request("PUT", &path)
                    .await
                    .map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }

    /// Answers the next change of this part with this HTTP status and does not carry it out.
    ///
    /// # Errors
    /// Rejects a status that is no failure; preserves fixture closure and task failure.
    pub async fn fail_next_profile_change(
        &self,
        server: FfiProofServer,
        part: FfiProofProfilePart,
        status: u16,
    ) -> Result<(), FfiError> {
        let path = self.own_profile_path(server, part);
        self.with_server(server, move |server| async move {
            server
                .fail_next_rest("PUT", &path, status)
                .await
                .map_err(failure)
        })
        .await
    }
}

impl FfiProductionProof {
    fn own_profile_path(&self, server: FfiProofServer, part: FfiProofProfilePart) -> String {
        let user = self.registered_user(server);
        let part = match part {
            FfiProofProfilePart::Words => "",
            FfiProofProfilePart::Presence => "/status",
            FfiProofProfilePart::Photo => "/avatar",
            FfiProofProfilePart::Banner => "/banner",
        };
        format!("/users/{user}{part}")
    }
}
