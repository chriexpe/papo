//! GIF favorites as one library: provider and owned favorites share one newest-first order,
//! and an owned GIF taken out of the favorites can be starred again by its identity, because
//! the session keeps the copy it let go of.

use super::*;
use papo_sdk::{Gif, LibraryGif, OwnedGifError};
use sha2::Digest;

fn giphy(name: &str) -> Gif {
    Gif {
        id: name.into(),
        url: format!("https://example.invalid/{name}.gif"),
        page_url: format!("https://example.invalid/{name}"),
        ..Gif::default()
    }
}

#[test]
fn provider_and_owned_favorites_interleave_newest_favorite_first() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _, _) = accounts(&f).await?;
        let expressions = session.expressions();
        expressions.favorite_gif(giphy("first"), true).await?;
        let owned_first = acquire(&f, &session, 51, false).await?;
        expressions.favorite_gif(giphy("second"), true).await?;
        let owned_second = acquire(&f, &session, 52, true).await?;
        // Starring an older favorite again brings it to the front.
        expressions.favorite_gif(giphy("first"), true).await?;
        assert_eq!(
            expressions.snapshot().await?.favorites,
            [
                LibraryGif::Provider(giphy("first")),
                LibraryGif::Owned(owned_second),
                LibraryGif::Provider(giphy("second")),
                LibraryGif::Owned(owned_first),
            ]
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn an_unfavorited_owned_gif_is_favorited_again_by_id_with_its_bytes_and_sources() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _, _) = accounts(&f).await?;
        let expressions = session.expressions();
        let uploaded = source(&f, &[&session], 41, false).await?;
        let owned = expressions
            .acquire_owned_gif(uploaded.clone(), "kept.gif".into())
            .await?;
        expressions.favorite_owned_gif(owned.id, false).await?;
        // Nothing else refers to it, and the original is gone: only the session's hold is left.
        deny(&f, &uploaded).await?;
        session.media().clear_cache().await?;
        f.client().handle().trim_disk().await?;
        session.media().collect_orphans().await?;

        expressions.favorite_owned_gif(owned.id, true).await?;
        assert_eq!(
            expressions.snapshot().await?.favorites,
            [LibraryGif::Owned(owned.clone())]
        );
        assert_eq!(read(&session, &owned).await?, gif(41));
        assert_eq!(
            expressions
                .saved_owned_gif(uploaded)
                .await?
                .map(|gif| gif.id),
            Some(owned.id),
            "the sources it was saved from came back with it"
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn saving_the_same_gif_again_after_unfavoriting_leaves_one_favorite_not_two() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _, _) = accounts(&f).await?;
        let expressions = session.expressions();
        let uploaded = source(&f, &[&session], 44, false).await?;
        let first = expressions
            .acquire_owned_gif(uploaded.clone(), "first.gif".into())
            .await?;
        expressions.favorite_owned_gif(first.id, false).await?;
        let again = expressions
            .acquire_owned_gif(uploaded, "again.gif".into())
            .await?;
        assert_ne!(again.id, first.id);
        assert!(matches!(
            expressions.favorite_owned_gif(first.id, true).await,
            Err(OwnedGifError::Unavailable)
        ));
        assert_eq!(
            expressions.snapshot().await?.favorites,
            [LibraryGif::Owned(again)]
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn an_unfavorited_owned_gif_with_no_copy_left_is_unavailable_after_a_restart() -> Result {
    let mut f = Fixture::new(Config::default())?;
    let (account, owned) = f.run(async {
        let (session, _, _) = accounts(&f).await?;
        let owned = acquire(&f, &session, 42, false).await?;
        session
            .expressions()
            .favorite_owned_gif(owned.id, false)
            .await?;
        Ok::<_, Box<dyn std::error::Error>>((session.account(), owned))
    })??;
    f.reopen()?;
    f.run(async {
        let session = f.client().handle().wait_for_session(account).await?;
        fixture::online(&session).await?;
        assert!(matches!(
            session
                .expressions()
                .favorite_owned_gif(owned.id, true)
                .await,
            Err(OwnedGifError::Unavailable)
        ));
        assert_eq!(
            session.expressions().snapshot().await?.favorites,
            [] as [LibraryGif; 0]
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn removing_the_account_lets_go_of_the_gifs_its_session_held_after_unfavoriting() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _, _) = accounts(&f).await?;
        let owned = acquire(&f, &session, 43, false).await?;
        session
            .expressions()
            .favorite_owned_gif(owned.id, false)
            .await?;
        let digest: [u8; 32] = sha2::Sha256::digest(gif(43)).into();
        let content = papo_sdk::DataRoot::new(f.profile.path()).media_content(&digest);
        assert!(content.exists(), "the session holds the unfavorited copy");
        // The removed account's session handle is still alive here, as a client's may be.
        f.client()
            .handle()
            .remove_account(session.account())
            .await?;
        assert!(!content.exists());
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}
