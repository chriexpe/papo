//! The proof account's sign-in on the loopback server: who owns the server, links that set a new
//! password, and a server that answers late or refuses. Every observation still travels through the
//! real SDK boundary.

use std::sync::Arc;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_seed::{CREATED_AT, USERNAME, failure},
};

/// One request about how somebody signs in, whose answer can be held or refused.
#[derive(Clone, Copy, uniffi::Enum)]
pub enum FfiProofAccountStep {
    /// Signing in with a password.
    SignIn,
    /// Reading the account's active sessions.
    ReadSessions,
    /// Ending one of them, or all.
    EndSession,
    /// What comes before the account's own new password.
    PreparePassword,
    /// The account's own new password.
    ChangePassword,
    /// Setting a new password with a link.
    UseRecoveryLink,
}

impl FfiProofAccountStep {
    fn route(self, user: &str) -> (&'static str, String) {
        match self {
            Self::SignIn => ("POST", "/auth/login".into()),
            Self::ReadSessions => ("GET", "/auth/connected_devices".into()),
            Self::EndSession => ("POST", "/auth/drop_connection".into()),
            Self::PreparePassword => ("POST", format!("/users/{user}/reset")),
            Self::ChangePassword => ("PUT", format!("/users/{user}/password")),
            Self::UseRecoveryLink => ("POST", "/auth/password_reset".into()),
        }
    }
}

#[uniffi::export]
impl FfiProductionProof {
    /// Makes the proof's account the owner of its server. As on the backend nobody hears of it: an
    /// account finds it when it signs in or connects again.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn make_account_owner(&self, server: FfiProofServer) -> Result<(), FfiError> {
        let account = self.registered_user(server).to_owned();
        self.with_server(server, move |server| async move {
            let details = serde_json::json!({
                "id": "00000000-0000-4000-8000-000000000000",
                "name": papo_test_server::Config::default().server_name,
                "icon_format": "",
                "public": true,
                "created_at": CREATED_AT,
                "owner_id": account,
                "owner_username": USERNAME,
            });
            let details = serde_json::from_value(details).map_err(|_| FfiError::InvalidInput)?;
            server.set_server_info(details).await;
            Ok(())
        })
        .await
    }

    /// Makes a token that sets a new password for the proof's account, once. The caller keeps it out
    /// of everything it prints.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn issue_recovery_token(&self, server: FfiProofServer) -> Result<String, FfiError> {
        self.with_server(server, |server| async move {
            server
                .issue_password_reset(USERNAME)
                .await
                .ok_or(FfiError::NotFound)
        })
        .await
    }

    /// Holds the next answer to this request, after the server has made it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or inability to install the barrier.
    pub async fn hold_account_step(
        &self,
        server: FfiProofServer,
        step: FfiProofAccountStep,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let (method, path) = step.route(self.registered_user(server));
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
    pub async fn fail_next_account_step(
        &self,
        server: FfiProofServer,
        step: FfiProofAccountStep,
        status: u16,
    ) -> Result<(), FfiError> {
        let (method, path) = step.route(self.registered_user(server));
        self.with_server(server, move |server| async move {
            server
                .fail_next_rest(method, &path, status)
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
        capabilities::FfiServerCapabilitiesState,
        operation_profile::FfiPasswordResetPreparation,
        operation_result::FfiOperationValue,
        production_proof::FfiProofConfig,
        test_support::{MemorySecrets, TestResult},
    };

    #[test]
    fn an_owner_gets_a_link_for_somebody_else_and_a_refusal_happens_once() -> TestResult {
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
            let client = proof.client()?;
            let id = proof.login(server).await?.account().server_id;
            let auth = client.auth(&id)?;
            auth.register("newcomer".into(), "Secret-Enough-1".into())
                .await?;
            proof.make_account_owner(server).await?;

            let session = proof.replace_account(server).await?;
            let patience = Duration::from_secs(10);
            tokio::time::timeout(patience, async {
                loop {
                    let view = session.observe_account_capabilities().snapshot();
                    if let FfiServerCapabilitiesState::Available { value } = view.server {
                        return value.reset_other_password;
                    }
                    tokio::task::yield_now().await;
                }
            })
            .await?
            .then_some(())
            .ok_or("the account does not own its server")?;

            let newcomer = auth
                .login("newcomer".into(), "Secret-Enough-1".into(), 0)
                .await?
                .account()
                .user_id;
            let answer = session
                .operations()
                .prepare_password_reset(newcomer)
                .await?;
            assert!(matches!(
                answer.value,
                FfiOperationValue::PasswordReset {
                    value: FfiPasswordResetPreparation::Link { .. }
                }
            ));

            let step = FfiProofAccountStep::UseRecoveryLink;
            proof.fail_next_account_step(server, step, 429).await?;
            for is_refused in [true, false] {
                let token = proof.issue_recovery_token(server).await?;
                let used = auth.password_reset(token, "Secret-Enough-2".into()).await;
                assert_eq!(used.is_err(), is_refused);
            }
            Ok(())
        });
        proof.shutdown()?;
        result
    }
}
