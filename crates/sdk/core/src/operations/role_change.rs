//! One change of one role, merged over the role as the server holds it now. The backend only replaces
//! a role whole, which is `roles`' request; whether a change is allowed stays the backend's to say.

use super::{
    OperationError, OperationReceipt, Operations,
    roles::{Role, RoleGrants, RoleUpdate},
};
use papo_api::Uuid;

/// One of the eight permissions that a role can give.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum RolePermission {
    /// Manage server settings.
    ManageServer,
    /// Manage channels and their overrides.
    ManageChannels,
    /// Manage roles and assignments.
    ManageRoles,
    /// Manage webhook identities and credentials.
    ManageWebhooks,
    /// Stored by the backend, whose ban route still asks for `ManageServer`.
    BanMembers,
    /// Pin messages.
    PinMessage,
    /// Mention everyone.
    EveryoneMessage,
    /// Send attachments.
    SendAttachment,
}

impl RolePermission {
    /// All eight, in the order in which clients list them.
    pub const ALL: [Self; 8] = [
        Self::ManageServer,
        Self::ManageChannels,
        Self::ManageRoles,
        Self::ManageWebhooks,
        Self::BanMembers,
        Self::PinMessage,
        Self::EveryoneMessage,
        Self::SendAttachment,
    ];
}

impl RoleGrants {
    /// Whether `permission` is given.
    #[must_use]
    pub const fn gives(&self, permission: RolePermission) -> bool {
        match permission {
            RolePermission::ManageServer => self.manage_server,
            RolePermission::ManageChannels => self.manage_channels,
            RolePermission::ManageRoles => self.manage_roles,
            RolePermission::ManageWebhooks => self.manage_webhooks,
            RolePermission::BanMembers => self.ban_members,
            RolePermission::PinMessage => self.pin_message,
            RolePermission::EveryoneMessage => self.everyone_message,
            RolePermission::SendAttachment => self.send_attachment,
        }
    }

    /// Gives `permission`, or takes it away.
    pub const fn set(&mut self, permission: RolePermission, given: bool) {
        let grant = match permission {
            RolePermission::ManageServer => &mut self.manage_server,
            RolePermission::ManageChannels => &mut self.manage_channels,
            RolePermission::ManageRoles => &mut self.manage_roles,
            RolePermission::ManageWebhooks => &mut self.manage_webhooks,
            RolePermission::BanMembers => &mut self.ban_members,
            RolePermission::PinMessage => &mut self.pin_message,
            RolePermission::EveryoneMessage => &mut self.everyone_message,
            RolePermission::SendAttachment => &mut self.send_attachment,
        };
        *grant = given;
    }
}

/// What to change about a role. Everything else of it stays as the server holds it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RoleChange {
    /// Another name; the backend checks uniqueness and its 32-character limit.
    Name(String),
    /// Another colour as `#RRGGBB`, or none.
    Color(Option<String>),
    /// One permission given or taken away.
    Permission(RolePermission, bool),
}

impl RoleChange {
    /// `current` with this change.
    /// # Errors
    /// Returns `InvalidData` when `current` omits its name or a permission: neither is ever guessed.
    fn over(self, current: &Role) -> Result<RoleUpdate, OperationError> {
        let name = current.name.clone().ok_or(OperationError::InvalidData)?;
        let mut update = RoleUpdate::rename(current, name)?;
        match self {
            Self::Name(name) => update.name = name,
            Self::Color(color) => update.color = color,
            Self::Permission(permission, given) => update.permissions.set(permission, given),
        }
        Ok(update)
    }
}

impl Operations {
    /// Changes one thing about a role. The backend replaces a role whole, so it is read back first and
    /// the rest is sent as the server holds it. Changes of one account's roles run one at a time, each
    /// merged over what the one before it saved. Somebody else's change between the read-back and the
    /// save is lost: the backend offers no compare-and-swap.
    /// # Errors
    /// Returns the read-back's failure, `NotFound` when the role is gone, `InvalidData` when the
    /// server's answer leaves out a part of it, or the save's typed rejection, stale generation or
    /// uncertain dispatch; never retries.
    pub async fn change_role(
        &self,
        role: Uuid,
        change: RoleChange,
    ) -> Result<OperationReceipt<Role>, OperationError> {
        // A second change waits for this one to be saved, then reads it back.
        let _role = self.session.inner.role_serial.lock().await;
        let current = self
            .roles()
            .await?
            .value
            .roles
            .unwrap_or_default()
            .into_iter()
            .find(|held| held.id.as_deref().and_then(|id| id.parse().ok()) == Some(role))
            .ok_or(OperationError::NotFound)?;
        self.update_role(role, change.over(&current)?).await
    }
}

#[cfg(test)]
mod tests {
    //! A change touches one part of the role and never invents another, without network access.

    use super::*;

    fn role(grants: RoleGrants) -> Role {
        Role {
            name: Some("Bakers".into()),
            color: Some("#E0A030".into()),
            permissions: Some(grants.into()),
            ..Role::default()
        }
    }

    #[test]
    fn every_permission_is_changed_alone() {
        for changed in RolePermission::ALL {
            for given in [true, false] {
                let mut before = RoleGrants::default();
                for permission in RolePermission::ALL {
                    before.set(permission, !given);
                }
                let update = RoleChange::Permission(changed, given)
                    .over(&role(before))
                    .unwrap();
                for permission in RolePermission::ALL {
                    let expected = if permission == changed { given } else { !given };
                    assert_eq!(
                        update.permissions.gives(permission),
                        expected,
                        "{permission:?}"
                    );
                }
                assert_eq!(update.name, "Bakers");
                assert_eq!(update.color.as_deref(), Some("#E0A030"));
            }
        }
    }

    #[test]
    fn a_name_and_a_colour_leave_the_permissions() {
        let grants = RoleGrants {
            manage_webhooks: true,
            ..RoleGrants::default()
        };
        let named = RoleChange::Name("Cooks".into())
            .over(&role(grants))
            .unwrap();
        assert_eq!((named.name.as_str(), named.permissions), ("Cooks", grants));
        let plain = RoleChange::Color(None).over(&role(grants)).unwrap();
        assert_eq!((plain.color, plain.permissions), (None, grants));
    }

    #[test]
    fn a_role_that_is_not_wholly_known_is_not_changed() {
        let unknown = Role {
            permissions: Some(papo_api::wire::RolePermissions::default()),
            ..role(RoleGrants::default())
        };
        let nameless = Role {
            name: None,
            ..role(RoleGrants::default())
        };
        for incomplete in [unknown, nameless] {
            assert!(matches!(
                RoleChange::Color(None).over(&incomplete),
                Err(OperationError::InvalidData)
            ));
        }
    }
}
