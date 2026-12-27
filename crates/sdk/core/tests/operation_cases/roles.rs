//! What an account changes about roles and bans, and what it knows of them afterwards. Acknowledged
//! role membership refresh updates requested profiles without roster refetch.
use super::{Fixture, Result, setup};
use papo_sdk::{
    ApiError, ApiProblemKind, ClientError, OperationError, RefreshStatus, Session, Uuid,
    operations::{
        role_change::{RoleChange, RolePermission},
        roles::{CreateRoleRequest, RoleGrants},
    },
    permissions::global_permissions,
};

#[test]
fn assignment_and_removal_update_already_requested_profile_roles() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (session, person, _) = setup(&f).await?;
        let user = person.account().user();
        session.profiles(&[user]).await?;
        let role = session
            .operations()
            .create_role(CreateRoleRequest {
                name: "fixture-role".into(),
                ..Default::default()
            })
            .await?;
        let role = role.value.id.ok_or("missing role")?.parse()?;
        let receipt = session.operations().assign_role(user, role).await?;
        assert_eq!(receipt.refresh, RefreshStatus::Updated);
        let resources = session.subscribe_resources().borrow().clone();
        assert!(resources.profiles.get(user).is_some());
        let assignments = resources
            .users
            .get(user)
            .and_then(|summary| summary.roles.as_ref())
            .ok_or("missing assignments")?;
        assert!(assignments.contains(&role));
        let receipt = session.operations().remove_role(user, role).await?;
        assert_eq!(receipt.refresh, RefreshStatus::Updated);
        let resources = session.subscribe_resources().borrow().clone();
        assert!(resources.profiles.get(user).is_some());
        let assignments = resources
            .users
            .get(user)
            .and_then(|summary| summary.roles.as_ref())
            .ok_or("missing assignments")?;
        assert!(!assignments.contains(&role));
        let requests = f.server().take_operation_requests().await;
        assert!(
            !requests
                .iter()
                .any(|(method, path, _, _)| method == "GET" && path == "/users")
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

/// Makes a role without colour or permissions as `session` and gives its ID.
async fn create(session: &Session, name: &str) -> Result<Uuid> {
    let role = session
        .operations()
        .create_role(CreateRoleRequest {
            name: name.into(),
            color: Some("#E0A030".into()),
            permissions: Some(RoleGrants::default().into()),
            users: None,
        })
        .await?;
    Ok(role.value.id.ok_or("missing role")?.parse()?)
}

#[test]
fn role_changes_at_once_all_land() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (session, _, _) = setup(&f).await?;
        let role = create(&session, "Bakers").await?;
        let operations = session.operations();
        let (name, pins, files) = tokio::join!(
            operations.change_role(role, RoleChange::Name("Cooks".into())),
            operations.change_role(
                role,
                RoleChange::Permission(RolePermission::PinMessage, true)
            ),
            operations.change_role(
                role,
                RoleChange::Permission(RolePermission::SendAttachment, true)
            ),
        );
        for receipt in [name?, pins?, files?] {
            assert_eq!(receipt.refresh, RefreshStatus::Updated);
        }
        let resources = session.subscribe_resources().borrow().clone();
        let held = resources.roles.get(role).ok_or("missing role")?;
        assert_eq!(held.name.as_deref(), Some("Cooks"));
        assert_eq!(held.color.as_deref(), Some("#E0A030"), "kept");
        assert_eq!(held.permissions.pin_message, Some(true));
        assert_eq!(held.permissions.send_attachment, Some(true));
        assert_eq!(held.permissions.manage_server, Some(false), "kept");
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_role_loses_its_colour_and_a_missing_one_is_not_found() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (session, _, _) = setup(&f).await?;
        let role = create(&session, "Bakers").await?;
        let operations = session.operations();
        operations
            .change_role(role, RoleChange::Color(None))
            .await?;
        let resources = session.subscribe_resources().borrow().clone();
        let held = resources.roles.get(role).ok_or("missing role")?;
        assert_eq!(held.color, None);
        operations.delete_role(role).await?;
        assert!(matches!(
            operations.change_role(role, RoleChange::Color(None)).await,
            Err(OperationError::NotFound)
        ));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_taken_role_name_is_told_apart() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (session, _, _) = setup(&f).await?;
        create(&session, "Bakers").await?;
        let role = create(&session, "Cooks").await?;
        let refused = session
            .operations()
            .change_role(role, RoleChange::Name("Bakers".into()))
            .await;
        let Err(OperationError::Session(ClientError::Api(ApiError::Problem { problem, .. }))) =
            refused
        else {
            return Err("the name was taken".into());
        };
        assert_eq!(problem.kind(), ApiProblemKind::RoleNameTaken);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn an_account_that_deletes_its_own_role_knows_what_it_may_still_do() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (session, _, _) = setup(&f).await?;
        let own = session.account().user();
        let role = create(&session, "Bakers").await?;
        let operations = session.operations();
        operations
            .change_role(
                role,
                RoleChange::Permission(RolePermission::ManageRoles, true),
            )
            .await?;
        operations.assign_role(own, role).await?;
        let resources = session.subscribe_resources().borrow().clone();
        assert!(global_permissions(&resources, own)?.manage_roles);
        operations.delete_role(role).await?;
        let resources = session.subscribe_resources().borrow().clone();
        assert!(!global_permissions(&resources, own)?.manage_roles);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_ban_and_its_end_show_in_the_member_list() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (session, person, _) = setup(&f).await?;
        let user = person.account().user();
        for banned in [true, false] {
            let receipt = session.operations().set_banned(user, banned).await?;
            assert_eq!(receipt.refresh, RefreshStatus::Updated);
            let resources = session.subscribe_resources().borrow().clone();
            let member = resources.users.get(user).ok_or("missing user")?;
            assert_eq!(member.banned, Some(banned));
            assert!(resources.members.contains(user), "still listed");
        }
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}
