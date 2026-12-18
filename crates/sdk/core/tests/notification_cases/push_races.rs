//! Ambiguous backend-global token transfers and signout admission races.
use super::*;
#[test]
fn ambiguous_transfer_retains_prior_possible_owner_after_new_owner_delete_404() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (first, second, _) = setup(&f).await?;
        first
            .notifications()
            .register_push(device("synthetic-token"))
            .await?;
        f.server()
            .fail_next_rest("PUT", "/users/me/push-device", 503)
            .await?;
        assert_eq!(
            second
                .notifications()
                .register_push(device("synthetic-token"))
                .await?,
            PushRegistration::Unknown
        );
        assert_eq!(
            second
                .notifications()
                .unregister_push_device(device("synthetic-token"))
                .await?,
            PushRegistration::Unknown
        );
        assert_eq!(
            f.server().push_owner("synthetic-token").await,
            Some(first.account().user().to_string())
        );
        assert_eq!(
            first.notifications().unregister_push().await?,
            PushRegistration::Removed
        );
        assert!(f.server().push_owner("synthetic-token").await.is_none());
        // A newer DELETE acknowledgment says nothing about completion of the earlier PUT.
        assert_eq!(
            second
                .notifications()
                .register_push(device("synthetic-token"))
                .await?,
            PushRegistration::TokenFenced
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}
#[test]
fn signout_closes_registration_admission_before_remote_logout_dispatch() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (first, _, _) = setup(&f).await?;
        first
            .notifications()
            .register_push(device("synthetic-token"))
            .await?;
        let mut hold = f.server().hold_next_request("POST", "/auth/logout").await?;
        let copy = first.clone();
        let logout = tokio::spawn(async move { copy.auth().logout().await });
        hold.wait_started().await?;
        assert!(
            first
                .notifications()
                .register_push(device("synthetic-token"))
                .await
                .is_err()
        );
        assert!(f.server().push_owner("synthetic-token").await.is_none());
        hold.release();
        logout.await??;
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn first_wake_after_registration_delivers_only_new_messages_even_after_rotation() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (first, second, channel) = setup(&f).await?;
        let user = first.account().user();
        let at = timestamp();
        let notification = |id| row(id, channel, second.account().user(), user, &at);
        f.server()
            .set_notifications(user, vec![notification(1)])
            .await?;
        let service = first.notifications();
        assert_eq!(
            service.register_push(device("first-token")).await?,
            PushRegistration::Registered
        );
        f.server()
            .set_notifications(user, vec![notification(1), notification(2)])
            .await?;
        assert_eq!(
            service.register_push(device("second-token")).await?,
            PushRegistration::Registered
        );
        let client = f.client().handle();
        let report = client.push_wake(first.account(), deadline()).await?;
        assert_eq!(report.deliveries.len(), 1);
        assert!(
            client
                .push_wake(first.account(), deadline())
                .await?
                .deliveries
                .is_empty()
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn ordinary_push_requires_history_and_all_messages_and_claims_once() -> Result {
    let f = Fixture::new(papo_test_server::Config::default())?;
    f.run(async {
        let (first, second, channel) = setup(&f).await?;
        let client = f.client().handle();
        first
            .notifications()
            .register_push(device("ordinary"))
            .await?;
        f.server()
            .set_channel(papo_sdk::Channel {
                id: Some(channel.to_string()),
                r#type: Some("text".into()),
                name: Some("fixture".into()),
                position: Some(0),
                notification_settings: Some("all".into()),
                permissions: Some(vec![]),
                ..Default::default()
            })
            .await?;
        let message = Uuid::from_u128(7100);
        let wake =
            || client.push_wake_with_hint(first.account(), Some((channel, message)), deadline());
        assert!(wake().await?.deliveries.is_empty());
        f.server()
            .seed_messages(
                &channel.to_string(),
                vec![papo_api::wire::Message {
                    id: Some(message.to_string()),
                    channel_id: Some(channel.to_string()),
                    author_id: Some(second.account().user().to_string()),
                    created_at: Some(timestamp()),
                    ..Default::default()
                }],
            )
            .await?;
        let mut settings = first.notifications().settings().await?;
        settings
            .channels
            .insert(channel, papo_sdk::ChannelNotificationMode::Mentions);
        first.notifications().set_settings(settings.clone()).await?;
        assert!(wake().await?.deliveries.is_empty());
        settings.channels.remove(&channel);
        first.notifications().set_settings(settings).await?;
        let report = wake().await?;
        assert_eq!(report.deliveries.len(), 1);
        assert_eq!(report.deliveries[0].target.message, message);
        assert!(wake().await?.deliveries.is_empty());
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}
