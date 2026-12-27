//! What happens on the loopback server when an account changes the channels: whether everyone hears of
//! it, and a server that answers late or refuses. Every observation still travels through the real
//! SDK boundary.

use std::sync::Arc;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_seed::failure,
};

/// One request that changes the channels.
#[derive(Clone, uniffi::Enum)]
pub enum FfiProofChannelChange {
    /// A new channel or category.
    Creation,
    /// The name and topic of a channel, which are sent together.
    Words {
        /// Channel UUID.
        channel_id: String,
    },
    /// The place of a channel, and its category with it.
    Place {
        /// Channel UUID.
        channel_id: String,
    },
    /// What a role may do in a channel.
    Access {
        /// Channel UUID.
        channel_id: String,
        /// Role UUID.
        role_id: String,
    },
    /// Its end.
    Deletion {
        /// Channel UUID.
        channel_id: String,
    },
}

impl FfiProofChannelChange {
    fn route(self) -> (&'static str, String) {
        match self {
            Self::Creation => ("POST", "/channels".into()),
            Self::Words { channel_id } => ("PUT", format!("/channels/{channel_id}")),
            Self::Place { channel_id } => {
                ("PUT", format!("/channels/{channel_id}/change_position"))
            }
            Self::Access {
                channel_id,
                role_id,
            } => (
                "PUT",
                format!("/channels/{channel_id}/permissions/{role_id}"),
            ),
            Self::Deletion { channel_id } => ("DELETE", format!("/channels/{channel_id}")),
        }
    }
}

#[uniffi::export]
impl FfiProductionProof {
    /// From now on everyone hears of a channel that a request changed, the account that asked for it
    /// included, as on the backend. Until then the loopback server takes such a change in silence.
    ///
    /// # Errors
    /// Returns fixture closure or failure to execute the task.
    pub async fn announce_channels(&self, server: FfiProofServer) -> Result<(), FfiError> {
        self.with_server(server, |server| async move {
            server.announce_channels().await;
            Ok(())
        })
        .await
    }

    /// Holds the next change of this kind before the loopback server has it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or inability to install the barrier.
    pub async fn hold_channel_change(
        &self,
        server: FfiProofServer,
        change: FfiProofChannelChange,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let (method, path) = change.route();
        let hold = self
            .with_server(server, move |server| async move {
                server
                    .hold_next_request(method, &path)
                    .await
                    .map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }

    /// Answers the next change of this kind with this HTTP status and does not carry it out.
    ///
    /// # Errors
    /// Rejects a status that is no failure; preserves fixture closure and task failure.
    pub async fn fail_next_channel_change(
        &self,
        server: FfiProofServer,
        change: FfiProofChannelChange,
        status: u16,
    ) -> Result<(), FfiError> {
        let (method, path) = change.route();
        self.with_server(server, move |server| async move {
            server
                .fail_next_rest(method, &path, status)
                .await
                .map_err(failure)
        })
        .await
    }
}
