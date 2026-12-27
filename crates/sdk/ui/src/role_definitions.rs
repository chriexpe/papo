//! The server's roles with what each of them gives, for the pages that change them. What a name or a
//! person shows of a role is `people`'s `RoleLabel`.

use crate::{
    PeopleListSubscription, PeopleService, RoleLabel,
    resource_list::{self, List},
};
use papo_sdk::{ResourceSnapshot, RoleFlags, Uuid, operations::roles::RoleGrants};

/// One role as the server defines it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RoleDefinition {
    /// Its identity, name and colour.
    pub label: RoleLabel,
    /// What it gives. None when the server left out one of the eight permissions: such a role
    /// cannot be changed, as a change sends all of them.
    pub grants: Option<RoleGrants>,
}

impl PeopleService {
    /// The roles in the server's order, oldest first, with every change of what they give.
    #[must_use]
    pub fn role_definitions(&self) -> PeopleListSubscription<RoleDefinition> {
        resource_list::subscribe(self.session.subscribe_resources(), List::Roles, definition)
    }
}

fn definition(snapshot: &ResourceSnapshot, id: Uuid) -> RoleDefinition {
    RoleDefinition {
        label: crate::people::role(snapshot, id),
        grants: snapshot
            .roles
            .get(id)
            .and_then(|record| grants(&record.permissions)),
    }
}

/// None when one of the eight is not known.
fn grants(flags: &RoleFlags) -> Option<RoleGrants> {
    Some(RoleGrants {
        manage_server: flags.manage_server?,
        manage_channels: flags.manage_channels?,
        manage_roles: flags.manage_roles?,
        manage_webhooks: flags.manage_webhooks?,
        ban_members: flags.ban_members?,
        pin_message: flags.pin_message?,
        everyone_message: flags.everyone_message?,
        send_attachment: flags.send_attachment?,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_permission_that_the_server_leaves_out_is_not_taken_for_a_refusal() {
        let mut flags = RoleFlags {
            manage_server: Some(false),
            manage_channels: Some(false),
            manage_roles: Some(true),
            manage_webhooks: Some(false),
            ban_members: Some(false),
            pin_message: Some(false),
            everyone_message: Some(false),
            send_attachment: Some(false),
        };
        assert!(grants(&flags).is_some_and(|grants| grants.manage_roles));
        flags.pin_message = None;
        assert_eq!(grants(&flags), None);
    }
}
