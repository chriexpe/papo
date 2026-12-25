//! Direct conversations on the loopback server: which ones the account has, and what the other
//! person writes. Every observation still travels through the real SDK boundary.

use papo_sdk_ui::sdk;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_seed::{CREATED_AT, direct_conversation_id, failure, publish_all},
};

#[uniffi::export]
impl FfiProductionProof {
    /// Lists a direct conversation with each of these seeded members, by their creation order, in
    /// place of the ones the account had, and returns the conversations' IDs in the same order.
    /// Works before the first login too. A conversation keeps its messages when it leaves the list.
    ///
    /// # Errors
    /// Rejects a member that was not seeded; preserves fixture closure and task failure.
    pub async fn set_direct_conversations(
        &self,
        server: FfiProofServer,
        members: Vec<u32>,
    ) -> Result<Vec<String>, FfiError> {
        let account = self.registered_user(server).to_owned();
        let mut conversations = Vec::with_capacity(members.len());
        for member in members {
            conversations.push(sdk::DirectConversation {
                id: direct_conversation_id(member),
                user: self.seed(server).member(member)?,
                created_at: CREATED_AT.into(),
                ..sdk::DirectConversation::default()
            });
        }
        let ids = conversations.iter().map(|dm| dm.id.clone()).collect();
        self.with_server(server, move |server| async move {
            server
                .set_direct_conversations(&account, conversations)
                .await
                .map_err(failure)
        })
        .await?;
        Ok(ids)
    }

    /// Lets this member write to the account, in a conversation that is listed.
    ///
    /// # Errors
    /// Rejects a member that was not seeded, a count outside 1..=10,000 and exhausted fixture
    /// identity/time space; preserves fixture closure, task failure and the loopback server's
    /// refusal of a conversation that is not listed.
    pub async fn publish_direct_messages(
        &self,
        server: FfiProofServer,
        member: u32,
        count: u32,
    ) -> Result<Vec<String>, FfiError> {
        let messages = self.seed(server).publish_direct(member, count)?;
        self.with_server(server, move |server| publish_all(server, messages))
            .await
    }
}
