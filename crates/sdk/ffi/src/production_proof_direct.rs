//! Direct conversations on the loopback server: which ones the account has, and what the other
//! person writes and refuses. Every observation still travels through the real SDK boundary.

use std::sync::Arc;

use papo_sdk_ui::sdk;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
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

    /// Holds the next answer to a request for the list of direct conversations, after the server has
    /// made it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or inability to install the barrier.
    pub async fn hold_direct_conversations(
        &self,
        server: FfiProofServer,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let hold = self
            .with_server(server, |server| async move {
                server.hold_next_rest("GET", "/dms").await.map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }

    /// Refuses when the account asks next about its conversation with this member, as the backend
    /// does between two people of whom one blocked the other. The backend also leaves such a
    /// conversation out of the list, which `set_direct_conversations` does.
    ///
    /// # Errors
    /// Rejects a member that was not seeded; preserves fixture closure and task failure.
    pub async fn refuse_next_direct_lookup(
        &self,
        server: FfiProofServer,
        member: u32,
    ) -> Result<(), FfiError> {
        self.seed(server).member(member)?;
        let path = format!("/dms/{}", direct_conversation_id(member));
        self.refuse_next_as_blocked(server, "GET", path).await
    }
}

impl FfiProductionProof {
    pub(super) async fn refuse_next_as_blocked(
        &self,
        server: FfiProofServer,
        method: &'static str,
        path: String,
    ) -> Result<(), FfiError> {
        let problem = serde_json::json!({
            "type": "/errors/dm-blocked", "title": "Blocked", "status": 403,
        });
        self.with_server(server, move |server| async move {
            server
                .queue_operation_response(method, &path, 403, problem)
                .await
                .map_err(failure)
        })
        .await
    }
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use super::*;
    use crate::{
        error::{FfiProblemKind, FfiRequestFailure},
        operation_result::{FfiOperationError, FfiRefreshFault, FfiRefreshStatus},
        production_proof::FfiProofConfig,
        session::FfiSession,
        test_support::{MemorySecrets, TestResult},
    };

    /// Runs `body` with an account that is online and has a conversation with member 1.
    fn with_conversation<F>(
        body: impl FnOnce(Arc<FfiProductionProof>, Arc<FfiSession>, String) -> F,
    ) -> TestResult
    where
        F: Future<Output = TestResult>,
    {
        let directory = tempfile::tempdir()?;
        let proof = FfiProductionProof::open(
            directory.path().to_string_lossy().into_owned(),
            FfiProofConfig {
                messages_per_channel: 1,
                members: 2,
                channels: 2,
            },
            Arc::new(MemorySecrets::default()),
        )?;
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()?;
        let result = runtime.block_on(async {
            let server = FfiProofServer::Primary;
            let ids = proof.set_direct_conversations(server, vec![1]).await?;
            let session = proof.login(server).await?;
            tokio::time::timeout(
                Duration::from_secs(10),
                proof.wait_online(Arc::clone(&session)),
            )
            .await??;
            body(Arc::clone(&proof), session, ids[0].clone()).await
        });
        proof.shutdown()?;
        result
    }

    #[test]
    fn a_question_about_a_conversation_is_refused_once() -> TestResult {
        with_conversation(|proof, session, id| async move {
            let server = FfiProofServer::Primary;
            assert!(proof.refuse_next_direct_lookup(server, 2).await.is_err());
            proof.refuse_next_direct_lookup(server, 1).await?;
            let operations = session.operations();
            let refusal = operations.direct_conversation(id.clone()).await;
            assert!(matches!(
                refusal,
                Err(FfiOperationError::Session {
                    reason: FfiError::Request {
                        reason: FfiRequestFailure::Problem {
                            status: 403,
                            kind: FfiProblemKind::DirectMessageBlocked,
                        }
                    }
                })
            ));
            operations.direct_conversation(id).await?;
            Ok(())
        })
    }

    #[test]
    fn a_change_during_a_held_list_is_told_to_the_operation() -> TestResult {
        with_conversation(|proof, session, _| async move {
            let server = FfiProofServer::Primary;
            let member = proof.member_id(server, 1)?;
            let hold = proof.hold_direct_conversations(server).await?;
            let blocking = tokio::spawn({
                let operations = session.operations();
                async move { operations.block_user(member).await }
            });
            tokio::time::timeout(Duration::from_secs(10), hold.wait_started()).await??;
            proof.rename_channel(server, 0, "renamed".into()).await?;
            tokio::time::timeout(Duration::from_secs(10), async {
                while !session
                    .observe_channels()
                    .snapshot()
                    .items
                    .iter()
                    .any(|channel| channel.name.as_deref() == Some("renamed"))
                {
                    tokio::task::yield_now().await;
                }
            })
            .await?;
            hold.release();
            assert!(matches!(
                blocking.await??.refresh,
                FfiRefreshStatus::Warning {
                    reason: FfiRefreshFault::ConcurrentChange
                }
            ));
            Ok(())
        })
    }
}
