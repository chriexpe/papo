//! An account's GIF favorites as its stars show them (`docs/design.md` §16.4): GIPHY's GIFs by
//! GIPHY's ID, the account's own saved copies by theirs, and, for each conversation GIF it could
//! keep a copy of, what the SDK said of it (a saved copy, none, or one on its way). Also which GIF
//! a star stands for and how its favorite is kept.
//!
//! Pure: the shell reads the SDK (`shell::gif_favorites`, `shell::owned_gifs`) and writes here;
//! views read. The favorites themselves are the SDK's, kept per account on the device.

use std::collections::{HashMap, HashSet};
use std::hash::{Hash, Hasher};

use papo_sdk::{Gif, OwnedGifSource, Uuid};
use papo_sdk_ui::OwnedGifCandidate;

/// A GIF that takes a star, and how its favorite is kept.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum FavoriteGif {
    /// A GIPHY link's GIF: its favorite is GIPHY's ID, the same GIF on every server.
    Provider(Gif),
    /// One of the account's own saved copies, by its ID (a picker tile).
    Owned(Uuid),
    /// Any other conversation GIF (an uploaded `.gif`, a relayed GIF picture): starring it keeps
    /// the account's own copy of the file.
    Candidate(OwnedGifCandidate),
    /// A conversation GIF whose saved copy `id` the SDK named: its star writes that copy, in the
    /// same queue as the copy's picker tile, and keeps the file again from `from` when the copy
    /// can no longer be made a favorite.
    Copy { id: Uuid, from: OwnedGifCandidate },
}

impl FavoriteGif {
    /// Its identity among the account's favorites.
    pub(crate) fn key(&self) -> FavoriteKey {
        match self {
            FavoriteGif::Provider(gif) => FavoriteKey::Provider(gif.id.clone()),
            FavoriteGif::Owned(id) | FavoriteGif::Copy { id, .. } => FavoriteKey::Owned(*id),
            FavoriteGif::Candidate(candidate) => {
                FavoriteKey::Source(SourceKey(candidate.source.clone()))
            }
        }
    }

    /// The conversation GIF it was drawn from, when it is one that may be kept as a copy.
    pub(crate) fn source(&self) -> Option<SourceKey> {
        match self {
            FavoriteGif::Candidate(candidate)
            | FavoriteGif::Copy {
                from: candidate, ..
            } => Some(SourceKey(candidate.source.clone())),
            FavoriteGif::Provider(_) | FavoriteGif::Owned(_) => None,
        }
    }
}

/// A favorite's identity: what its writes and its star are keyed by.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(crate) enum FavoriteKey {
    Provider(String),
    Owned(Uuid),
    Source(SourceKey),
}

/// A conversation GIF's source, as a map key (the SDK's type is not `Hash`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct SourceKey(pub(crate) OwnedGifSource);

impl Hash for SourceKey {
    fn hash<H: Hasher>(&self, state: &mut H) {
        match &self.0 {
            OwnedGifSource::Attachment(id) => {
                0_u8.hash(state);
                id.hash(state);
            }
            OwnedGifSource::EmbedImage { embed, revision } => {
                1_u8.hash(state);
                embed.hash(state);
                revision.hash(state);
            }
        }
    }
}

/// What the stars know of a conversation GIF's saved copy.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum SavedCopy {
    /// The SDK is being asked.
    Asking,
    /// The account keeps no favorite copy of it.
    Missing,
    /// Saved as the account's own copy with this ID: a favorite while that copy is one.
    Saved(Uuid),
    /// A star was pressed and the copy is on its way: shown as a favorite until the SDK says.
    Keeping,
}

/// The favorites of one account the library's watch last posted.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct LibraryFavorites {
    /// GIPHY's GIFs, by GIPHY's ID.
    pub(crate) provider: HashSet<String>,
    /// The account's own copies, by their ID.
    pub(crate) owned: HashSet<Uuid>,
}

/// One account's GIF favorites as the stars show them.
#[derive(Clone, Debug, Default)]
pub(crate) struct FavoriteGifs {
    library: LibraryFavorites,
    /// What the SDK said of each conversation GIF the shell asked about.
    saved: HashMap<SourceKey, SavedCopy>,
}

impl FavoriteGifs {
    /// Whether `gif`'s star is filled.
    pub(crate) fn is_favorite(&self, gif: &FavoriteGif) -> bool {
        self.contains(&gif.key())
    }

    /// Whether the favorite `key` is one.
    pub(crate) fn contains(&self, key: &FavoriteKey) -> bool {
        match key {
            FavoriteKey::Provider(id) => self.library.provider.contains(id),
            FavoriteKey::Owned(id) => self.library.owned.contains(id),
            FavoriteKey::Source(source) => match self.saved.get(source) {
                Some(SavedCopy::Saved(id)) => self.library.owned.contains(id),
                Some(SavedCopy::Keeping) => true,
                Some(SavedCopy::Asking | SavedCopy::Missing) | None => false,
            },
        }
    }

    /// Whether nothing is a favorite or known of a conversation GIF.
    #[cfg(test)]
    pub(crate) fn is_empty(&self) -> bool {
        self.library.provider.is_empty() && self.library.owned.is_empty() && self.saved.is_empty()
    }

    /// The library's favorites are `library` now. What the shell knows of sources stays, but
    /// for those said to have no copy when a copy no source accounts for joined (made a
    /// favorite again from the picker's Recent): they may be its source, so they are asked
    /// again. Returns whether any was forgotten.
    pub(crate) fn set_library(&mut self, library: LibraryFavorites) -> bool {
        let accounted: HashSet<Uuid> = self
            .saved
            .values()
            .filter_map(|copy| match copy {
                SavedCopy::Saved(id) => Some(*id),
                _ => None,
            })
            .collect();
        let unaccounted = library
            .owned
            .iter()
            .any(|id| !self.library.owned.contains(id) && !accounted.contains(id));
        self.library = library;
        if !unaccounted {
            return false;
        }
        let before = self.saved.len();
        self.saved.retain(|_, copy| *copy != SavedCopy::Missing);
        self.saved.len() != before
    }

    /// The saved copy of conversation GIF `source`, when the SDK said which it is: its star
    /// writes that copy, so one copy has one write queue.
    pub(crate) fn saved_copy(&self, source: &SourceKey) -> Option<Uuid> {
        match self.saved.get(source) {
            Some(SavedCopy::Saved(id)) => Some(*id),
            _ => None,
        }
    }

    /// The star of `key` shows `favorite` at once, before the device keeps it. Unstarring a
    /// conversation GIF takes its saved copy out; starring one shows it while the copy comes.
    pub(crate) fn show(&mut self, key: &FavoriteKey, favorite: bool) {
        match key {
            FavoriteKey::Provider(id) => {
                if favorite {
                    self.library.provider.insert(id.clone());
                } else {
                    self.library.provider.remove(id);
                }
            }
            FavoriteKey::Owned(id) => {
                if favorite {
                    self.library.owned.insert(*id);
                } else {
                    self.library.owned.remove(id);
                }
            }
            FavoriteKey::Source(source) => {
                let copy = self
                    .saved
                    .entry(source.clone())
                    .or_insert(SavedCopy::Missing);
                match (favorite, *copy) {
                    (true, SavedCopy::Saved(id)) => {
                        self.library.owned.insert(id);
                    }
                    (true, _) => *copy = SavedCopy::Keeping,
                    (false, SavedCopy::Saved(id)) => {
                        self.library.owned.remove(&id);
                    }
                    (false, _) => *copy = SavedCopy::Missing,
                }
            }
        }
    }

    /// Conversation GIF `source` was saved as the account's own copy `gif`, a favorite.
    pub(crate) fn kept(&mut self, source: SourceKey, gif: Uuid) {
        self.saved.insert(source, SavedCopy::Saved(gif));
        self.library.owned.insert(gif);
    }

    /// Whether the SDK was asked (or is being asked) about `source`.
    pub(crate) fn knows(&self, source: &SourceKey) -> bool {
        self.saved.contains_key(source)
    }

    /// Whether `source`'s star is known yet: the SDK answered, or a star was pressed. Until
    /// then neither S nor a menu can say which way a press goes.
    pub(crate) fn settled(&self, source: &SourceKey) -> bool {
        matches!(
            self.saved.get(source),
            Some(SavedCopy::Missing | SavedCopy::Saved(_) | SavedCopy::Keeping)
        )
    }

    /// Whether any source `keep` refuses is held: what [`FavoriteGifs::retain_sources`] drops.
    pub(crate) fn holds_other_sources(&self, keep: impl Fn(&SourceKey) -> bool) -> bool {
        self.saved.keys().any(|source| !keep(source))
    }

    /// Only the sources `keep` names stay known (those shown, and those a press is on its way
    /// for), and one being kept: the map stays as large as a screen, and a source shown again
    /// is asked again.
    pub(crate) fn retain_sources(&mut self, keep: impl Fn(&SourceKey) -> bool) {
        self.saved
            .retain(|source, copy| *copy == SavedCopy::Keeping || keep(source));
    }

    /// The SDK is being asked about `source`.
    pub(crate) fn asking(&mut self, source: SourceKey) {
        self.saved.insert(source, SavedCopy::Asking);
    }

    /// The SDK said `source`'s favorite copy is `saved` (none: it keeps none). Taken only while
    /// the shell still waits for it: a star pressed meanwhile wins. Returns whether it was.
    pub(crate) fn answered(&mut self, source: &SourceKey, saved: Option<Uuid>) -> bool {
        let Some(copy) = self.saved.get_mut(source) else {
            return false;
        };
        if *copy != SavedCopy::Asking {
            return false;
        }
        *copy = saved.map_or(SavedCopy::Missing, SavedCopy::Saved);
        true
    }

    /// What is known of `source` is forgotten: the next time it shows, the SDK is asked again.
    pub(crate) fn forget(&mut self, source: &SourceKey) {
        self.saved.remove(source);
    }
}

#[cfg(test)]
mod tests {
    use std::collections::HashSet;

    use papo_sdk::{OwnedGifSource, Uuid};

    use super::{FavoriteGifs, FavoriteKey, LibraryFavorites, SourceKey};

    fn source() -> SourceKey {
        SourceKey(OwnedGifSource::EmbedImage {
            embed: Uuid::from_u128(7),
            revision: "r1".to_owned(),
        })
    }

    #[test]
    fn a_conversation_gif_is_a_favorite_while_its_saved_copy_is_one() {
        let mut favorites = FavoriteGifs::default();
        let key = FavoriteKey::Source(source());
        favorites.asking(source());
        assert!(!favorites.contains(&key), "unknown until the SDK says");
        assert!(favorites.answered(&source(), Some(Uuid::from_u128(1))));
        assert!(!favorites.contains(&key), "a copy that is no favorite");
        favorites.set_library(LibraryFavorites {
            provider: HashSet::new(),
            owned: HashSet::from([Uuid::from_u128(1)]),
        });
        assert!(favorites.contains(&key));
        favorites.show(&key, false);
        assert!(!favorites.contains(&key));
        assert!(!favorites.contains(&FavoriteKey::Owned(Uuid::from_u128(1))));
    }

    #[test]
    fn a_star_pressed_while_the_sdk_is_asked_wins_over_its_late_answer() {
        let mut favorites = FavoriteGifs::default();
        let key = FavoriteKey::Source(source());
        favorites.asking(source());
        favorites.show(&key, true);
        assert!(favorites.contains(&key), "shown while the copy comes");
        assert!(!favorites.answered(&source(), None));
        assert!(favorites.contains(&key));
        favorites.kept(source(), Uuid::from_u128(2));
        assert!(favorites.contains(&key));
        assert!(favorites.contains(&FavoriteKey::Owned(Uuid::from_u128(2))));
        // Its copy taken out in the picker: the conversation's star empties too.
        favorites.show(&FavoriteKey::Owned(Uuid::from_u128(2)), false);
        assert!(!favorites.contains(&key));
        favorites.show(&key, true);
        assert!(favorites.contains(&key), "starred again, the same copy");
        assert_eq!(favorites.saved_copy(&source()), Some(Uuid::from_u128(2)));
    }

    #[test]
    fn a_copy_no_source_accounts_for_asks_again_about_gifs_said_to_have_none() {
        let mut favorites = FavoriteGifs::default();
        favorites.asking(source());
        favorites.answered(&source(), None);
        assert!(favorites.knows(&source()));
        assert!(!favorites.set_library(LibraryFavorites::default()));
        assert!(favorites.set_library(LibraryFavorites {
            provider: HashSet::new(),
            owned: HashSet::from([Uuid::from_u128(3)]),
        }));
        assert!(!favorites.knows(&source()), "asked again");
    }
}
