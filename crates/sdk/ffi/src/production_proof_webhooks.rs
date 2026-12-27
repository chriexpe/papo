//! The loopback server's own webhooks. The SDK lists, changes and revokes them as it does a
//! backend's, which tells nobody of it.

use papo_sdk_ui::sdk;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_seed::CREATED_AT,
};

const MAX_WEBHOOKS: usize = 60;

/// One webhook of the server.
#[derive(Clone, uniffi::Record)]
pub struct FfiProofWebhook {
    /// The name that it was made with.
    pub name: String,
    /// The text channel that it posts in, by the order of the fixture.
    pub channel: u32,
}

#[uniffi::export]
impl FfiProductionProof {
    /// Gives the server exactly these webhooks. The one at a place keeps its identity, so a shorter
    /// list is what somebody else's revoking leaves. Nobody is told.
    ///
    /// # Errors
    /// Rejects more than 60 webhooks and a channel that was not seeded; preserves fixture closure
    /// and task failure.
    pub async fn set_webhooks(
        &self,
        server: FfiProofServer,
        webhooks: Vec<FfiProofWebhook>,
    ) -> Result<(), FfiError> {
        if webhooks.len() > MAX_WEBHOOKS {
            return Err(FfiError::InvalidInput);
        }
        let seed = self.seed(server);
        let webhooks = (0..)
            .zip(webhooks)
            .map(|(place, webhook)| {
                Ok(sdk::operations::webhooks::Webhook {
                    id: Some(webhook_id(place)),
                    channel_id: Some(seed.channel(webhook.channel)?),
                    name: Some(webhook.name),
                    created_at: Some(CREATED_AT.into()),
                    ..Default::default()
                })
            })
            .collect::<Result<Vec<_>, FfiError>>()?;
        self.with_server(server, move |server| async move {
            server.set_webhooks(webhooks).await;
            Ok(())
        })
        .await
    }
}

pub(super) fn webhook_id(place: u32) -> String {
    sdk::Uuid::from_u128(0x6500_0000_0000_4000_8000_0000_0000_0000 + u128::from(place)).to_string()
}
