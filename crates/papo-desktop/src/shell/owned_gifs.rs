//! The SDK's side of GIF favorites (`docs/design.md` §16.4): writing one (a GIPHY GIF by
//! GIPHY's ID; any other conversation GIF kept as the account's own copy, or that copy taken
//! out), asking which of the shown conversation GIFs already have a favorite copy, and making a
//! picked copy the attachment that sends it. Which GIF a star stands for and what the stars show
//! are `favorite_gifs`'; the write queue and the menus are `gif_favorites`'.

use std::collections::HashSet;
use std::sync::Arc;

use papo_sdk::{AccountId, Message, OutgoingMessage, OwnedGif, OwnedGifError, Session, Uuid};
use rune::Tx;

use super::Shell;
use crate::favorite_gifs::{FavoriteGif, SourceKey};
use crate::notice::Refusal;

/// Writes `gif`'s favorite (`favorite`) for `session`'s account. Starring a conversation GIF
/// keeps the account's own copy of its file (acquiring it already makes the copy a favorite);
/// unstarring it takes the copy saved from it out of the favorites. Returns the copy kept, when
/// one was.
///
/// # Errors
///
/// What to tell the reader: a full library, a file that can't be kept, or a failure.
pub(super) async fn write_favorite(
    session: &Session,
    gif: FavoriteGif,
    favorite: bool,
) -> Result<Option<OwnedGif>, Refusal> {
    let expressions = session.expressions();
    match gif {
        FavoriteGif::Provider(gif) => {
            expressions
                .favorite_gif(gif, favorite)
                .await
                .map_err(|error| {
                    log::debug!("a GIF favorite was not kept: {error}");
                    Refusal::Favorite
                })?;
            Ok(None)
        }
        FavoriteGif::Owned(id) => {
            expressions
                .favorite_owned_gif(id, favorite)
                .await
                .map_err(|error| refusal(&error))?;
            Ok(None)
        }
        FavoriteGif::Copy { id, from } => {
            match expressions.favorite_owned_gif(id, favorite).await {
                Ok(()) => Ok(None),
                // The copy is gone (taken out before this run, or pushed out since): starring
                // keeps the file again.
                Err(OwnedGifError::Unavailable) if favorite => expressions
                    .acquire_owned_gif(from.source, from.title)
                    .await
                    .map(Some)
                    .map_err(|error| refusal(&error)),
                Err(error) => Err(refusal(&error)),
            }
        }
        FavoriteGif::Candidate(candidate) if favorite => expressions
            .acquire_owned_gif(candidate.source, candidate.title)
            .await
            .map(Some)
            .map_err(|error| refusal(&error)),
        FavoriteGif::Candidate(candidate) => {
            let saved = expressions
                .saved_owned_gif(candidate.source)
                .await
                .map_err(|error| refusal(&error))?;
            if let Some(copy) = saved {
                expressions
                    .favorite_owned_gif(copy.id, false)
                    .await
                    .map_err(|error| refusal(&error))?;
            }
            Ok(None)
        }
    }
}

/// What the reader is told of an own copy the SDK did not keep or change.
fn refusal(error: &OwnedGifError) -> Refusal {
    log::debug!("an owned GIF favorite was not kept: {error}");
    match error {
        OwnedGifError::FavoriteLimit => Refusal::FavoritesFull,
        OwnedGifError::Unsupported | OwnedGifError::TooLarge | OwnedGifError::Image(_) => {
            Refusal::GifNotKept
        }
        _ => Refusal::Favorite,
    }
}

/// For each of conversation GIFs `sources`, at the same place, the ID of the favorite copy
/// `session`'s account keeps of it: one read for them all. None where it keeps none, or for
/// all when the SDK can't say (their stars then show empty, and a press keeps the copy, which
/// the SDK finds by its bytes).
pub(super) async fn saved_copies(session: &Session, sources: &[SourceKey]) -> Vec<Option<Uuid>> {
    let asked = sources.iter().map(|source| source.0.clone()).collect();
    match session.expressions().saved_owned_gifs(asked).await {
        Ok(saved) => saved
            .into_iter()
            .map(|copy| copy.map(|copy| copy.id))
            .collect(),
        Err(error) => {
            log::debug!("the GIFs' saved copies were not read: {error}");
            vec![None; sources.len()]
        }
    }
}

/// The message that sends the account's own copy `id`: that copy as its one attachment, as
/// any attachment is sent.
///
/// # Errors
///
/// The copy is gone, damaged, or can't be staged (`ExpressionService::select_owned_gif`).
pub(super) async fn owned_gif_message(
    session: &Session,
    id: Uuid,
) -> Result<OutgoingMessage, OwnedGifError> {
    let attachment = session.expressions().select_owned_gif(id).await?;
    Ok(OutgoingMessage {
        attachments: vec![attachment],
        ..OutgoingMessage::default()
    })
}

impl Shell {
    /// The conversation shows `messages` as `account`: of their GIFs that could be kept as the
    /// account's own copies, the SDK is asked in one read about those it wasn't asked about yet,
    /// whether a favorite copy of each is saved (their stars' fill). What is known of GIFs no
    /// longer shown is let go.
    pub(super) fn want_saved_copies<'a>(
        &mut self,
        account: AccountId,
        messages: impl Iterator<Item = &'a Arc<Message>>,
    ) {
        let shown: HashSet<SourceKey> = messages
            .flat_map(|message| papo_sdk_ui::owned_gif_candidates(message))
            .map(|candidate| SourceKey(candidate.source))
            .collect();
        let pressed = self.pressed_sources(account);
        let keep = |source: &SourceKey| shown.contains(source) || pressed.contains(source);
        let known = self.favorite_gifs(account);
        let asked: Vec<SourceKey> = shown
            .iter()
            .filter(|source| !known.knows(source))
            .cloned()
            .collect();
        let stale = known.holds_other_sources(keep);
        // Let go of the shared copy first, so changing it below doesn't copy the map.
        drop(known);
        if stale {
            self.favorite_gifs_mut(account).retain_sources(keep);
        }
        if asked.is_empty() {
            return;
        }
        self.ask_saved_copies(account, asked);
    }

    /// Asks the SDK, in one read, which favorite copies `account` keeps of `sources`.
    pub(super) fn ask_saved_copies(&mut self, account: AccountId, sources: Vec<SourceKey>) {
        if self.sdk.is_none() {
            return;
        }
        let favorites = self.favorite_gifs_mut(account);
        for source in &sources {
            favorites.asking(source.clone());
        }
        let Some(sdk) = &self.sdk else {
            return;
        };
        let updates = sdk.updates();
        sdk.run(move |client| async move {
            let Ok(session) = client.session(account) else {
                return;
            };
            let saved = saved_copies(&session, &sources).await;
            let answers = sources.into_iter().zip(saved).collect();
            updates.send_tx(move |shell, tx| shell.saved_copies_read(account, answers, tx));
        });
    }

    /// The SDK said which favorite copies `account` keeps of the GIFs it was asked about; a
    /// press that waited for one of them goes now. Returns whether a star's fill changed.
    pub(super) fn saved_copies_read(
        &mut self,
        account: AccountId,
        answers: Vec<(SourceKey, Option<Uuid>)>,
        tx: &mut Tx,
    ) -> bool {
        let favorites = self.favorite_gifs_mut(account);
        let mut changed = false;
        let mut settled = Vec::new();
        for (source, saved) in answers {
            changed |= favorites.answered(&source, saved) && saved.is_some();
            settled.push(source);
        }
        for source in settled {
            if let Some(candidate) = self.gif.waiting_presses.remove(&(account, source)) {
                self.toggle_gif_favorite(account, FavoriteGif::Candidate(candidate), tx);
                changed = true;
            }
        }
        changed
    }
}

#[cfg(test)]
mod tests {
    use papo_sdk::OwnedGifError;

    use super::refusal;
    use crate::notice::Refusal;

    #[test]
    fn a_full_library_and_a_file_that_cant_be_kept_are_told_apart_from_a_failure() {
        assert_eq!(
            refusal(&OwnedGifError::FavoriteLimit),
            Refusal::FavoritesFull
        );
        assert_eq!(refusal(&OwnedGifError::TooLarge), Refusal::GifNotKept);
        assert_eq!(refusal(&OwnedGifError::Unsupported), Refusal::GifNotKept);
        assert_eq!(refusal(&OwnedGifError::Unavailable), Refusal::Favorite);
    }
}
