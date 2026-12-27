//! A loopback server that answers late or refuses while somebody looks after the server itself, its
//! emoji, its webhooks and its audit log. Every observation still travels through the real SDK boundary.

use std::sync::Arc;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_emojis::emoji_id,
    production_proof_hold::FfiProofHold,
    production_proof_seed::failure,
    production_proof_webhooks::webhook_id,
};

/// One request whose answer can be held or refused.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiProofServerRequest {
    /// Changing the server itself.
    ChangeServer,
    /// Adding an emoji.
    CreateEmoji,
    /// Deleting the emoji at this place of `set_emojis`.
    DeleteEmoji {
        /// Counted from zero.
        place: u32,
    },
    /// Listing the webhooks.
    ReadWebhooks,
    /// Making a webhook.
    CreateWebhook,
    /// Changing the webhook at this place of `set_webhooks`.
    ChangeWebhook {
        /// Counted from zero.
        place: u32,
    },
    /// Revoking the webhook at this place of `set_webhooks`.
    RevokeWebhook {
        /// Counted from zero.
        place: u32,
    },
    /// Reading a page of the audit log.
    ReadAuditLog,
}

impl FfiProofServerRequest {
    fn route(self) -> (&'static str, String) {
        match self {
            Self::ChangeServer => ("PATCH", "/server".into()),
            Self::CreateEmoji => ("POST", "/emojis".into()),
            Self::DeleteEmoji { place } => ("DELETE", format!("/emojis/{}", emoji_id(place))),
            Self::ReadWebhooks => ("GET", "/webhooks".into()),
            Self::CreateWebhook => ("POST", "/webhooks".into()),
            Self::ChangeWebhook { place } => ("PATCH", format!("/webhooks/{}", webhook_id(place))),
            Self::RevokeWebhook { place } => ("DELETE", format!("/webhooks/{}", webhook_id(place))),
            Self::ReadAuditLog => ("GET", "/admin/audit-logs".into()),
        }
    }
}

#[uniffi::export]
impl FfiProductionProof {
    /// Holds the next answer to this request, after the server has made it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or inability to install the barrier.
    pub async fn hold_server_request(
        &self,
        server: FfiProofServer,
        request: FfiProofServerRequest,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let (method, path) = request.route();
        let hold = self
            .with_server(server, move |server| async move {
                server.hold_next_rest(method, &path).await.map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }

    /// Answers the next of these requests with this status, and does nothing else for it.
    ///
    /// # Errors
    /// Rejects a status that is no failure; preserves fixture closure and task failure.
    pub async fn fail_next_server_request(
        &self,
        server: FfiProofServer,
        request: FfiProofServerRequest,
        status: u16,
    ) -> Result<(), FfiError> {
        let (method, path) = request.route();
        self.with_server(server, move |server| async move {
            server
                .fail_next_rest(method, &path, status)
                .await
                .map_err(failure)
        })
        .await
    }
}
