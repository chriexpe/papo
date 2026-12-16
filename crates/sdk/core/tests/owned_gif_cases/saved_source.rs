//! A message's GIF says whether this account already keeps it as a favourite: the owned GIF
//! remembers the sources it was saved from, including a second source with the same bytes, and
//! one lookup answers for all the GIFs a screen shows.

use super::*;

#[test]
fn a_saved_gif_is_found_by_each_source_it_was_saved_from_while_it_is_a_favorite() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, other, _) = accounts(&f).await?;
        let expressions = session.expressions();
        // The same bytes behind an upload and a relayed embed, and an unrelated GIF.
        let uploaded = source(&f, &[&session, &other], 21, false).await?;
        let relayed = source(&f, &[&session], 21, true).await?;
        let unrelated = source(&f, &[&session], 22, false).await?;
        assert!(
            expressions
                .saved_owned_gif(uploaded.clone())
                .await?
                .is_none()
        );

        let owned = expressions
            .acquire_owned_gif(uploaded.clone(), "a.gif".into())
            .await?;
        let found = |source: &OwnedGifSource| {
            let source = source.clone();
            let expressions = session.expressions();
            async move {
                Ok::<_, Box<dyn std::error::Error>>(
                    expressions.saved_owned_gif(source).await?.map(|gif| gif.id),
                )
            }
        };
        assert_eq!(found(&uploaded).await?, Some(owned.id));
        assert_eq!(found(&relayed).await?, None);
        assert_eq!(found(&unrelated).await?, None);
        // Another account's library is its own.
        assert!(
            other
                .expressions()
                .saved_owned_gif(uploaded.clone())
                .await?
                .is_none()
        );

        // Saving the same bytes from the embed keeps one GIF that both sources find.
        let again = expressions
            .acquire_owned_gif(relayed.clone(), "b.gif".into())
            .await?;
        assert_eq!(again.id, owned.id);
        assert_eq!(found(&uploaded).await?, Some(owned.id));
        assert_eq!(found(&relayed).await?, Some(owned.id));

        expressions.favorite_owned_gif(owned.id, false).await?;
        assert_eq!(found(&uploaded).await?, None);
        assert_eq!(found(&relayed).await?, None);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn one_lookup_of_many_sources_answers_each_as_its_own_lookup_does_in_order() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _, _) = accounts(&f).await?;
        let expressions = session.expressions();
        let uploaded = source(&f, &[&session], 23, false).await?;
        let relayed = source(&f, &[&session], 23, true).await?;
        let unrelated = source(&f, &[&session], 24, false).await?;
        let other = source(&f, &[&session], 26, true).await?;
        let owned = expressions
            .acquire_owned_gif(uploaded.clone(), "a.gif".into())
            .await?;
        expressions
            .acquire_owned_gif(relayed.clone(), "b.gif".into())
            .await?;
        let second = expressions
            .acquire_owned_gif(other.clone(), "c.gif".into())
            .await?;
        let asked = vec![
            unrelated.clone(),
            relayed.clone(),
            other.clone(),
            uploaded.clone(),
            unrelated,
        ];
        let mut one_by_one = Vec::new();
        for source in asked.clone() {
            one_by_one.push(expressions.saved_owned_gif(source).await?);
        }
        let batched = expressions.saved_owned_gifs(asked).await?;
        assert_eq!(batched, one_by_one);
        assert_eq!(
            batched,
            [None, Some(owned.clone()), Some(second), Some(owned), None]
        );
        assert_eq!(expressions.saved_owned_gifs(Vec::new()).await?, []);
        assert!(matches!(
            expressions
                .saved_owned_gifs(vec![uploaded, OwnedGifSource::Attachment(Uuid::nil())])
                .await,
            Err(papo_sdk::OwnedGifError::InvalidInput)
        ));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}
