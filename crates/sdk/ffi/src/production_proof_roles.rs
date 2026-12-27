//! Roles and bans on the loopback server: rights for the account that is not the owner, somebody else
//! who deletes a role, and a server that answers late or refuses. Every observation still travels
//! through the real SDK boundary.

use std::sync::Arc;

use papo_sdk_ui::sdk::{
    self,
    operations::roles::{RoleGrants, RolePermissions},
};

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_seed::failure,
    server_roles::FfiRolePermission,
};

/// One request with which somebody changes the roles of a server or who has access.
#[derive(Clone, uniffi::Enum)]
pub enum FfiProofRoleStep {
    /// Making a role.
    Create,
    /// Changing its name, its colour or a permission.
    Change {
        /// Which role.
        role_id: String,
    },
    /// Giving a role to somebody.
    Give {
        /// To whom.
        user_id: String,
    },
    /// Banning somebody, or letting them back.
    Ban {
        /// Whom.
        user_id: String,
    },
}

impl FfiProofRoleStep {
    fn route(self) -> (&'static str, String) {
        match self {
            Self::Create => ("POST", "/roles".into()),
            Self::Change { role_id } => ("PUT", format!("/roles/{role_id}")),
            Self::Give { user_id } => ("POST", format!("/users/{user_id}/roles")),
            Self::Ban { user_id } => ("PUT", format!("/users/{user_id}/ban")),
        }
    }
}

#[uniffi::export]
impl FfiProductionProof {
    /// Gives the proof's account a role called "Helpers" with these permissions and no others, and
    /// returns its ID. An account that is signed in hears of it at once.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn give_account_rights(
        &self,
        server: FfiProofServer,
        permissions: Vec<FfiRolePermission>,
    ) -> Result<String, FfiError> {
        let mut grants = RoleGrants::default();
        for permission in permissions {
            grants.set(permission.into(), true);
        }
        let role = sdk::Role {
            id: Some(HELPERS.into()),
            name: Some("Helpers".into()),
            permissions: Some(RolePermissions::from(grants)),
            ..sdk::Role::default()
        };
        let account = self.registered_user(server).to_owned();
        self.with_server(server, move |server| async move {
            server.give_role(&account, role).await.map_err(failure)
        })
        .await?;
        Ok(HELPERS.into())
    }

    /// Deletes a role as somebody else would. An account that is signed in hears of it at once.
    ///
    /// # Errors
    /// Rejects an unknown role; preserves fixture closure and task failure.
    pub async fn delete_role(
        &self,
        server: FfiProofServer,
        role_id: String,
    ) -> Result<(), FfiError> {
        self.with_server(server, move |server| async move {
            server.delete_role(&role_id).await.map_err(failure)
        })
        .await
    }

    /// Holds the next of these requests before the loopback server has it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or inability to install the barrier.
    pub async fn hold_role_step(
        &self,
        server: FfiProofServer,
        step: FfiProofRoleStep,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let (method, path) = step.route();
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

    /// Answers the next of these requests with this status, and does nothing else for it.
    ///
    /// # Errors
    /// Rejects a status that is no failure; preserves fixture closure and task failure.
    pub async fn fail_next_role_step(
        &self,
        server: FfiProofServer,
        step: FfiProofRoleStep,
        status: u16,
    ) -> Result<(), FfiError> {
        let (method, path) = step.route();
        self.with_server(server, move |server| async move {
            server
                .fail_next_rest(method, &path, status)
                .await
                .map_err(failure)
        })
        .await
    }
}

const HELPERS: &str = "64000000-0000-4000-8000-0000000000f1";

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use super::*;
    use crate::{
        capabilities::FfiServerCapabilitiesState,
        production_proof::FfiProofConfig,
        test_support::{MemorySecrets, TestResult},
    };

    #[test]
    fn an_account_gets_rights_with_a_role_and_loses_them_with_it() -> TestResult {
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
            let session = proof.login(server).await?;
            let patience = Duration::from_secs(10);
            tokio::time::timeout(patience, proof.wait_online(Arc::clone(&session))).await??;
            let may_manage_roles = async |expected: bool| {
                tokio::time::timeout(patience, async {
                    loop {
                        let view = session.observe_account_capabilities().snapshot();
                        if let FfiServerCapabilitiesState::Available { value } = view.server
                            && value.manage_roles == expected
                        {
                            return;
                        }
                        tokio::task::yield_now().await;
                    }
                })
                .await
            };
            may_manage_roles(false).await?;
            let role = proof
                .give_account_rights(server, vec![FfiRolePermission::ManageRoles])
                .await?;
            may_manage_roles(true).await?;
            let roles = session.observe_server_roles().snapshot().items;
            assert_eq!(roles[0].label.id, role);
            assert_eq!(roles[0].grants, Some(vec![FfiRolePermission::ManageRoles]));
            proof.delete_role(server, role).await?;
            may_manage_roles(false).await?;
            assert!(session.observe_server_roles().snapshot().items.is_empty());
            Ok(())
        });
        proof.shutdown()?;
        result
    }
}
