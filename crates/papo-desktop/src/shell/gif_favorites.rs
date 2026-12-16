//! GIF favorites from the shell's side (`docs/design.md` §16.4): whether a GIF is one (the
//! account's library, as its watch last posted it, and what the SDK said of conversation GIFs'
//! saved copies), and starring or unstarring one, from the star on a conversation GIF or a picker
//! tile, S on a focused GIF message, Ctrl+D in the picker, or the message and media menus. Any
//! GIF takes a star: a GIPHY link's favorite is GIPHY's ID; any other conversation GIF is kept as
//! the account's own copy (`owned_gifs`). Adding is said once, politely. Writes for one GIF go
//! one at a time, in order, and the library's posts don't undo one on its way. The favorites
//! themselves are the SDK's (`ExpressionService`), kept per account on the device.

use std::collections::HashSet;
use std::sync::Arc;

use papo_sdk::{AccountId, LibraryGif, Message, OwnedGif, Uuid};
use rune::{LiveRegion, Tx};

use super::Shell;
use crate::favorite_gifs::{FavoriteGif, FavoriteGifs, FavoriteKey, LibraryFavorites, SourceKey};
use crate::gif_star::GifAt;
use crate::icons;
use crate::menu::{MenuAction, MenuItem};
use crate::message_media::received::MediaAt;
use crate::notice::Refusal;
use crate::strings;
use crate::timeline::TimelineKey;

/// A GIF's favorite on its way to the device, by account and the favorite's identity. While
/// one is held, a write is on its way (what it keeps travels with it); a toggle meanwhile only
/// changes what the next one keeps.
pub(crate) struct FavoriteWrite {
    gif: FavoriteGif,
    /// What the star shows, and the last write will have kept.
    wanted: bool,
}

impl Shell {
    /// Message `id`'s GIF at `at`, in the shown conversation `key`, becomes a favorite or stops
    /// being one (S, the menus). Returns whether the message carries a GIF that takes a star.
    pub(crate) fn star_message_gif(
        &mut self,
        key: TimelineKey,
        id: Uuid,
        at: GifAt,
        tx: &mut Tx,
    ) -> bool {
        let Some(gif) = self
            .tabs
            .shown()
            .filter(|open| open.key == key)
            .and_then(|open| open.message(id))
            .and_then(|(message, _)| crate::gif_star::gif_at(message, at))
        else {
            return false;
        };
        self.toggle_gif_favorite(key.account, gif, tx);
        true
    }

    /// The GIF the picture at `at` shows, when it takes a star.
    pub(crate) fn media_gif(&self, at: MediaAt) -> Option<FavoriteGif> {
        self.media_gif_of(at).map(|(_, gif)| gif)
    }

    /// Where in its message the picture at `at` is, and its GIF, when it takes a star: a link's
    /// preview, or an attachment.
    pub(super) fn media_gif_of(&self, at: MediaAt) -> Option<(GifAt, FavoriteGif)> {
        let message = self.message_at(at)?;
        let place = match self.preview_at(at) {
            Some(papo_sdk_ui::LinkPreview::Media(media)) => GifAt::Embed(media.embed),
            Some(papo_sdk_ui::LinkPreview::Card(_)) => return None,
            None => {
                let attachment = self.attachment_at(at)?;
                GifAt::Attachment(crate::media_store::attachment_id(&attachment)?)
            }
        };
        let gif = crate::gif_star::gif_at(&message, place)?;
        Some((place, gif))
    }

    /// The message menu's item for `message`'s GIF (message `id` in `key`): "Add to favorites"
    /// or "Remove from favorites", with S; none for a message whose GIF takes no star, or whose
    /// copy the SDK hasn't said is kept or not yet (the item can't say which).
    pub(super) fn favorite_item(
        &self,
        key: TimelineKey,
        id: Uuid,
        message: &Message,
    ) -> Option<MenuItem> {
        let gif = crate::gif_star::gif_at(message, GifAt::First)?;
        self.favorite_item_for(key, id, GifAt::First, &gif)
    }

    /// The menus' item for `gif`, at `at` in message `id` of `key`; none until its star is
    /// known (`favorite_item`).
    pub(super) fn favorite_item_for(
        &self,
        key: TimelineKey,
        id: Uuid,
        at: GifAt,
        gif: &FavoriteGif,
    ) -> Option<MenuItem> {
        if !self.star_settled(key.account, gif) {
            return None;
        }
        let (name, label, shape) = if self.is_favorite_gif(key.account, gif) {
            (
                "menu-fav-remove",
                strings::fav_remove(),
                &icons::STAR_FILLED,
            )
        } else {
            ("menu-fav-add", strings::fav_add(), &icons::STAR)
        };
        let item = MenuItem::plain(name, label, MenuAction::FavoriteGif { key, id, at }, false)
            .with_icon(shape)
            .with_shortcut(strings::shortcut_favorite());
        Some(item)
    }

    /// Whether `gif`'s star is known: always for a GIPHY GIF or a picker tile; for a
    /// conversation GIF, once the SDK said whether its copy is kept (or a press settled it).
    fn star_settled(&self, account: AccountId, gif: &FavoriteGif) -> bool {
        gif.source()
            .is_none_or(|source| self.favorite_gifs(account).settled(&source))
    }

    /// The conversation GIFs of `account` a press is on its way for, or waits on the SDK's
    /// answer for: what the shell keeps knowing of them while they are off screen.
    pub(super) fn pressed_sources(&self, account: AccountId) -> HashSet<SourceKey> {
        let written = self
            .gif
            .favorite_writes
            .iter()
            .filter(|((of, _), _)| *of == account)
            .filter_map(|((_, _), write)| write.gif.source());
        let asked = self
            .gif
            .waiting_presses
            .keys()
            .filter(|(of, _)| *of == account)
            .map(|(_, source)| source.clone());
        written.chain(asked).collect()
    }

    /// `account`'s GIF favorites as the stars show them.
    pub(crate) fn favorite_gifs(&self, account: AccountId) -> Arc<FavoriteGifs> {
        self.activity
            .get(&account)
            .map(|activity| Arc::clone(&activity.favorite_gifs))
            .unwrap_or_default()
    }

    /// `account`'s GIF favorites, to change what the stars show.
    pub(super) fn favorite_gifs_mut(&mut self, account: AccountId) -> &mut FavoriteGifs {
        Arc::make_mut(&mut self.activity.entry(account).or_default().favorite_gifs)
    }

    /// Whether `gif` is one of `account`'s favorites.
    pub(crate) fn is_favorite_gif(&self, account: AccountId, gif: &FavoriteGif) -> bool {
        self.favorite_gifs(account).is_favorite(gif)
    }

    /// `gif` becomes one of `account`'s favorites, or stops being one. The star shows it at
    /// once. Writes for one GIF go one at a time, in order: a toggle while one is on its way
    /// only changes what the next one writes. Adding is said once, politely.
    pub(crate) fn toggle_gif_favorite(
        &mut self,
        account: AccountId,
        gif: FavoriteGif,
        tx: &mut Tx,
    ) {
        // Before the SDK says whether a conversation GIF's copy is kept, a press can't know which
        // way it goes: it asks first, and goes with the answer (`owned_gifs`).
        if !self.star_settled(account, &gif)
            && let FavoriteGif::Candidate(candidate) = gif
        {
            let source = SourceKey(candidate.source.clone());
            let asking = self.favorite_gifs(account).knows(&source);
            self.gif
                .waiting_presses
                .insert((account, source.clone()), candidate);
            if !asking {
                self.ask_saved_copies(account, vec![source]);
            }
            return;
        }
        // A conversation GIF whose saved copy the SDK named is that copy: the picker's star and
        // its writes share one queue.
        let gif = match gif {
            FavoriteGif::Candidate(candidate) => {
                let source = SourceKey(candidate.source.clone());
                match self.favorite_gifs(account).saved_copy(&source) {
                    Some(id) => FavoriteGif::Copy {
                        id,
                        from: candidate,
                    },
                    None => FavoriteGif::Candidate(candidate),
                }
            }
            gif => gif,
        };
        let favorite = !self.is_favorite_gif(account, &gif);
        let key = gif.key();
        self.favorite_gifs_mut(account).show(&key, favorite);
        if favorite {
            tx.announce(strings::fav_added(), LiveRegion::Polite);
        }
        if let Some(write) = self.gif.favorite_writes.get_mut(&(account, key.clone())) {
            write.wanted = favorite;
            write.gif = gif;
            return;
        }
        self.gif.favorite_writes.insert(
            (account, key.clone()),
            FavoriteWrite {
                gif: gif.clone(),
                wanted: favorite,
            },
        );
        self.write_favorite(account, key, gif, favorite);
    }

    /// Writes `gif`'s favorite (`favorite`) to the device, for the write held at `key`; it must
    /// land, even as the app quits.
    fn write_favorite(
        &mut self,
        account: AccountId,
        key: FavoriteKey,
        gif: FavoriteGif,
        favorite: bool,
    ) {
        let Some(sdk) = &self.sdk else {
            self.gif.favorite_writes.remove(&(account, key));
            return;
        };
        // Keeping a copy fetches the file, which the exit fence cancels rather than waits for
        // (nothing is kept until it is whole); other writes are local and must land.
        let fetches = favorite && gif.source().is_some();
        let updates = sdk.updates();
        let work = move |client: papo_sdk::ClientHandle| async move {
            let written = match client.session(account) {
                Ok(session) => super::owned_gifs::write_favorite(&session, gif, favorite).await,
                Err(_) => Err(Refusal::Favorite),
            };
            updates.send_tx(move |shell, tx| {
                shell.favorite_written(account, &key, favorite, written, tx);
                true
            });
        };
        if fetches {
            sdk.run(work);
        } else {
            sdk.finish(work);
        }
    }

    /// A write of `key`'s favorite (`favorite`) landed (`written`: the copy kept, when it saved
    /// one), or didn't. If a later toggle wants otherwise, the next write goes out; a refusal is
    /// said and the device's library is read again, so the stars show what it keeps.
    fn favorite_written(
        &mut self,
        account: AccountId,
        key: &FavoriteKey,
        favorite: bool,
        written: Result<Option<OwnedGif>, Refusal>,
        tx: &mut Tx,
    ) {
        let entry = (account, key.clone());
        let Some(write) = self.gif.favorite_writes.get(&entry) else {
            return;
        };
        let (mut gif, wanted) = (write.gif.clone(), write.wanted);
        let kept = match written {
            Ok(kept) => kept,
            Err(refusal) => {
                self.gif.favorite_writes.remove(&entry);
                self.refuse(refusal, tx);
                if let Some(source) = gif.source() {
                    // Asked again the next time it shows.
                    self.favorite_gifs_mut(account).forget(&source);
                    self.want_media();
                }
                self.reread_favorites(account);
                return;
            }
        };
        if let (Some(source), Some(copy)) = (gif.source(), kept) {
            let favorites = self.favorite_gifs_mut(account);
            favorites.kept(source.clone(), copy.id);
            if wanted != favorite {
                // A toggle since the copy left shows what it asked, and takes out that copy.
                favorites.show(&FavoriteKey::Owned(copy.id), wanted);
                favorites.show(&FavoriteKey::Source(source), wanted);
                if let FavoriteGif::Copy { from, .. } = gif {
                    gif = FavoriteGif::Copy { id: copy.id, from };
                }
            }
        }
        if wanted == favorite {
            self.gif.favorite_writes.remove(&entry);
            return;
        }
        if let Some(write) = self.gif.favorite_writes.get_mut(&entry) {
            write.gif = gif.clone();
        }
        self.write_favorite(account, key.clone(), gif, wanted);
    }

    /// Reads `account`'s favorites from the device again, over what the stars showed.
    fn reread_favorites(&mut self, account: AccountId) {
        let Some(sdk) = &self.sdk else {
            return;
        };
        let updates = sdk.updates();
        sdk.run(move |client| async move {
            let Some(library) = (match client.session(account) {
                Ok(session) => session.expressions().snapshot().await.ok(),
                Err(_) => None,
            }) else {
                return;
            };
            let mut favorites = LibraryFavorites::default();
            for gif in library.favorites {
                match gif {
                    LibraryGif::Provider(gif) => {
                        favorites.provider.insert(gif.id);
                    }
                    LibraryGif::Owned(gif) => {
                        favorites.owned.insert(gif.id);
                    }
                }
            }
            updates.send(move |shell| {
                shell.favorites_posted(account, favorites);
                true
            });
        });
    }

    /// The library's watch (or a read) says `account`'s favorites are `library`: the stars
    /// follow, but for GIFs whose writes are still on their way, which show what was asked.
    pub(super) fn favorites_posted(&mut self, account: AccountId, library: LibraryFavorites) {
        let pending: Vec<(FavoriteKey, bool)> = self
            .gif
            .favorite_writes
            .iter()
            .filter(|((of, _), _)| *of == account)
            .map(|((_, key), write)| (key.clone(), write.wanted))
            .collect();
        let favorites = self.favorite_gifs_mut(account);
        let forgot = favorites.set_library(library);
        for (key, wanted) in pending {
            favorites.show(&key, wanted);
        }
        if forgot {
            // The shown GIFs said to have no copy are asked again.
            self.want_media();
        }
    }
}
