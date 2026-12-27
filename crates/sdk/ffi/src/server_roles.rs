//! The server's roles with what each of them gives, and changing one thing about a role. The labels that
//! names and people show are `people`'s, whole replacement `operation_roles`'.
use crate::{
    error::FfiError,
    identity::parse_uuid,
    operation_result::{FfiOperationError, FfiOperationResult, FfiOperationValue},
    operations::FfiOperations,
    people_records::FfiRoleLabel,
    session::FfiSession,
    subscription::PullStream,
};
use papo_sdk_ui as ui;
use std::sync::Arc;
use ui::sdk::operations::role_change::{RoleChange, RolePermission};

/// One of the eight permissions that a role can give.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiRolePermission {
    /// The server's name, picture and access, its emoji, its audit log, and banning people.
    ManageServer,
    /// Channels and who gets into them.
    ManageChannels,
    /// Roles and who has them.
    ManageRoles,
    /// Webhooks.
    ManageWebhooks,
    /// Stored by the backend, which still asks for `ManageServer` when somebody is banned.
    BanMembers,
    /// Pinning messages.
    PinMessage,
    /// Notifying everyone with one message.
    EveryoneMessage,
    /// Sending files in channels.
    SendAttachment,
}
impl From<FfiRolePermission> for RolePermission {
    fn from(value: FfiRolePermission) -> Self {
        match value {
            FfiRolePermission::ManageServer => Self::ManageServer,
            FfiRolePermission::ManageChannels => Self::ManageChannels,
            FfiRolePermission::ManageRoles => Self::ManageRoles,
            FfiRolePermission::ManageWebhooks => Self::ManageWebhooks,
            FfiRolePermission::BanMembers => Self::BanMembers,
            FfiRolePermission::PinMessage => Self::PinMessage,
            FfiRolePermission::EveryoneMessage => Self::EveryoneMessage,
            FfiRolePermission::SendAttachment => Self::SendAttachment,
        }
    }
}
impl From<RolePermission> for FfiRolePermission {
    fn from(value: RolePermission) -> Self {
        match value {
            RolePermission::ManageServer => Self::ManageServer,
            RolePermission::ManageChannels => Self::ManageChannels,
            RolePermission::ManageRoles => Self::ManageRoles,
            RolePermission::ManageWebhooks => Self::ManageWebhooks,
            RolePermission::BanMembers => Self::BanMembers,
            RolePermission::PinMessage => Self::PinMessage,
            RolePermission::EveryoneMessage => Self::EveryoneMessage,
            RolePermission::SendAttachment => Self::SendAttachment,
        }
    }
}

/// All permissions, in the order in which clients list them.
#[uniffi::export]
#[must_use]
pub fn role_permissions() -> Vec<FfiRolePermission> {
    RolePermission::ALL.into_iter().map(Into::into).collect()
}

/// One role as the server defines it.
#[derive(Clone, uniffi::Record)]
pub struct FfiServerRole {
    /// Its identity, name and colour.
    pub label: FfiRoleLabel,
    /// The permissions that it gives. Absent when the server left one out: such a role cannot be
    /// changed, as a change sends all of them.
    pub grants: Option<Vec<FfiRolePermission>>,
}
impl From<&ui::RoleDefinition> for FfiServerRole {
    fn from(value: &ui::RoleDefinition) -> Self {
        Self {
            label: (&value.label).into(),
            grants: value.grants.map(|grants| {
                RolePermission::ALL
                    .into_iter()
                    .filter(|&permission| grants.gives(permission))
                    .map(Into::into)
                    .collect()
            }),
        }
    }
}

crate::list_diff::define_list_diff!(FfiServerRoleDiff, FfiServerRole);
/// Atomic baseline of the server's roles.
#[derive(Clone, uniffi::Record)]
pub struct FfiServerRoleSnapshot {
    /// Projection sequence of this initial image.
    pub version: u64,
    /// Connection epoch supplying the roles.
    pub generation: u64,
    /// The roles in the server's order, oldest first.
    pub items: Vec<FfiServerRole>,
}
/// One ordered diff batch from the shared projection.
#[derive(Clone, uniffi::Record)]
pub struct FfiServerRoleUpdate {
    /// Projection sequence after this batch.
    pub version: u64,
    /// Connection epoch supplying these roles.
    pub generation: u64,
    /// Ordered edits; apply together before publishing the new stamp.
    pub diffs: Vec<FfiServerRoleDiff>,
}
/// Single-consumer list observation, bound to the creating account incarnation.
#[derive(uniffi::Object)]
pub struct FfiServerRoleSubscription {
    initial: FfiServerRoleSnapshot,
    stream: PullStream<ui::PeopleListUpdate<ui::RoleDefinition>>,
}
#[uniffi::export]
impl FfiServerRoleSubscription {
    /// Returns one coherent image of this shared projection.
    pub fn snapshot(&self) -> FfiServerRoleSnapshot {
        self.initial.clone()
    }
    /// Awaits the next shared publication; cancellation and source closure end this observer.
    ///
    /// # Errors
    /// Returns `FfiError::Busy` when another caller is already awaiting this observer.
    pub async fn next(&self) -> Result<Option<FfiServerRoleUpdate>, FfiError> {
        Ok(self.stream.next().await?.map(|value| FfiServerRoleUpdate {
            version: value.version,
            generation: value.generation.get(),
            diffs: value
                .diffs
                .into_iter()
                .map(|diff| FfiServerRoleDiff::map(diff, |item| item.as_ref().into()))
                .collect(),
        }))
    }
    /// Cancels this observation without clearing durable account state.
    pub fn cancel(&self) {
        self.stream.close();
    }
}

#[uniffi::export]
impl FfiSession {
    /// Observes the server's roles with what each of them gives. `observe_roles` tells of labels only.
    #[must_use]
    pub fn observe_server_roles(&self) -> Arc<FfiServerRoleSubscription> {
        let list = ui::PeopleService::new(self.inner.clone()).role_definitions();
        Arc::new(FfiServerRoleSubscription {
            initial: FfiServerRoleSnapshot {
                version: list.version,
                generation: list.generation.get(),
                items: list
                    .snapshot
                    .iter()
                    .map(|item| item.as_ref().into())
                    .collect(),
            },
            stream: PullStream::new(list.stream),
        })
    }
}

/// What to change about a role. Everything else of it stays as the server holds it.
#[derive(Clone, uniffi::Enum)]
pub enum FfiRoleChange {
    /// Another name.
    Name {
        /// At most 32 characters, which no other role has.
        name: String,
    },
    /// Another colour, or none.
    Colour {
        /// `#RRGGBB`.
        colour: Option<String>,
    },
    /// One permission given or taken away.
    Permission {
        /// Which one.
        permission: FfiRolePermission,
        /// Whether the role gives it from now on.
        given: bool,
    },
}
impl From<FfiRoleChange> for RoleChange {
    fn from(value: FfiRoleChange) -> Self {
        match value {
            FfiRoleChange::Name { name } => Self::Name(name),
            FfiRoleChange::Colour { colour } => Self::Color(colour),
            FfiRoleChange::Permission { permission, given } => {
                Self::Permission(permission.into(), given)
            }
        }
    }
}

#[uniffi::export]
impl FfiOperations {
    /// Changes one thing about a role. The backend replaces a role whole, so it is read back first and
    /// the rest is sent as the server holds it. Changes of one account's roles run one at a time, each
    /// merged over what the one before it saved.
    /// # Errors
    /// Returns the read-back's failure, `NotFound` when the role is gone, `InvalidData` when the
    /// server's answer leaves out a part of it, or the save's typed rejection, stale generation or
    /// uncertain dispatch; never retries.
    pub async fn change_role(
        &self,
        role_id: String,
        change: FfiRoleChange,
    ) -> Result<FfiOperationResult, FfiOperationError> {
        Ok(self.ack(
            self.inner
                .change_role(parse_uuid(&role_id)?, change.into())
                .await?,
            |value| FfiOperationValue::Role {
                value: value.into(),
            },
        ))
    }
}
