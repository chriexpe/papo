//! Held transport responses cannot cross a reconnect to retire newly authorized media.

use super::*;

#[test]
fn held_old_denial_cannot_revoke_media_fetched_after_reconnect() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _) = accounts(&f).await?;
        let id = Uuid::from_u128(2700);
        let source = MediaSource::Attachment(id);
        let path = format!("/attachments/{id}");
        let users = BTreeSet::from([session.account().user().to_string()]);
        let mut rejected = encoded(path.clone(), users.clone());
        rejected.status = 403;
        f.server().set_encoded_media(rejected).await?;
        let mut held = f.server().hold_next_rest("GET", &path).await?;
        let media = session.media();
        let request_source = source.clone();
        let pending = tokio::spawn(async move { media.fetch(request_source).await });
        held.wait_started().await?;
        session.reconnect()?;
        fixture::online(&session).await?;
        let mut authorized = encoded(path, users);
        authorized.bytes = vec![9; 8193];
        f.server().set_encoded_media(authorized).await?;
        assert_eq!(
            session.media().fetch(source.clone()).await?.value.bytes[0],
            9
        );
        held.release();
        assert!(matches!(
            pending.await?,
            Err(MediaError::Session(error)) if matches!(*error, papo_sdk::ClientError::Superseded)
        ));
        assert_eq!(session.media().cached(source).await?.value.bytes[0], 9);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_visible_read_rejoins_after_reconnect_under_the_new_generation() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _) = accounts(&f).await?;
        let id = Uuid::from_u128(2701);
        let path = format!("/attachments/{id}");
        let users = BTreeSet::from([session.account().user().to_string()]);
        f.server()
            .set_encoded_media(encoded(path.clone(), users))
            .await?;
        let mut held = f.server().hold_next_rest("GET", &path).await?;
        let original = session.generation();
        let media = session.media();
        let pending =
            tokio::spawn(async move { media.fetch_for_display(MediaSource::Attachment(id)).await });
        held.wait_started().await?;
        session.reconnect()?;
        fixture::online(&session).await?;
        let loaded = pending.await??;
        held.release();
        assert_ne!(loaded.generation, original);
        assert_eq!(loaded.generation, session.generation());
        assert!(!loaded.value.bytes.is_empty());
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}
