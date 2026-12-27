//! Roles as somebody else on the server gives and deletes them, announced as the backend announces
//! it. Leaves what a signed-in account asks for to `operation_requests`, and silent replacement of all
//! definitions to [`TestServer::set_roles`].

use papo_api::{
    gateway::{KnownEvent, RoleAddEvent, RoleDeleteEvent},
    wire::{Role, RoleSummary},
};

use crate::{Error, TestServer, controls::emit};

impl TestServer {
    /// Adds a role, in place of the one with its ID, gives it to an account and announces that.
    /// # Errors
    /// Returns [`Error::Configuration`] for an unknown account or a role without an ID.
    pub async fn give_role(&self, user_id: &str, role: Role) -> Result<(), Error> {
        let role_id = role.id.clone().ok_or(Error::Configuration)?;
        let mut state = self.state.lock().await;
        let resources = &mut state.resources;
        let profile = resources
            .profiles
            .get_mut(user_id)
            .ok_or(Error::Configuration)?;
        let assigned = profile.roles.get_or_insert_default();
        assigned.retain(|held| held.id.as_ref() != Some(&role_id));
        assigned.push(RoleSummary {
            id: role.id.clone(),
            name: role.name.clone(),
            color: role.color.clone(),
        });
        resources
            .roles
            .retain(|held| held.id.as_ref() != Some(&role_id));
        resources.roles.push(role);
        let event = KnownEvent::RoleAdd(Box::new(RoleAddEvent {
            user_id: user_id.into(),
            role_id,
        }));
        emit(&state, None, event)
    }

    /// Deletes a role, takes it from everybody and announces it.
    /// # Errors
    /// Returns [`Error::Configuration`] for an unknown role.
    pub async fn delete_role(&self, role_id: &str) -> Result<(), Error> {
        let mut state = self.state.lock().await;
        if !state.resources.delete_role(role_id) {
            return Err(Error::Configuration);
        }
        let event = KnownEvent::RoleDelete(Box::new(RoleDeleteEvent {
            role_id: role_id.into(),
        }));
        emit(&state, None, event)
    }
}
