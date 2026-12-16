//! The shell's bounded decoded picture cache. Each owner has one avatar at the largest size
//! requested of it. Profile cards can also retain a banner. Row snapshots share the pixels.
//! Each avatar's read is an [`AvatarRead`]: a failed one is read again when the account
//! reconnects, when its picture changes, and (a few times) when it is asked for again.

use std::collections::HashMap;

use papo_sdk::{AccountId, MediaError, MediaSource, Session, Uuid};
use rune::Image;

use crate::avatar_photos::{AvatarOwner, AvatarPhoto, AvatarPhotos};

// Includes negative reads and in-flight requests. A large roster should not grow the cache
// beyond a few screens of near-visible rows.
const MAX_ENTRIES: usize = 512;
const MAX_RGBA_BYTES: u64 = 16 * 1024 * 1024;
/// Failed reads in a row that asking for the avatar again retries. Past them, only a
/// reconnect or a change to the picture reads it again, so a picture that can never decode
/// is not fetched each time a view asks.
const ASKED_RETRIES: u8 = 3;

pub(super) type Whose = (AccountId, AvatarOwner);

#[derive(Clone, Default)]
pub(crate) struct Pictures {
    pub(crate) avatar: Option<Image>,
    pub(crate) banner: Option<Image>,
}

impl Pictures {
    fn rgba_bytes(&self) -> u64 {
        [&self.avatar, &self.banner]
            .into_iter()
            .flatten()
            .filter_map(Image::size)
            .map(|[w, h]| u64::from(w) * u64::from(h) * 4)
            .sum()
    }
}

/// Where an owner's avatar read stands.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum AvatarRead {
    /// The read under the entry's `avatar` ticket is out (or waits for the account's session).
    /// Should it fail, `asks_left` more asks read it again.
    Reading { asks_left: u8 },
    /// The last read showed its picture.
    Shown,
    /// The last read failed: the fetch, or the decode of what it fetched. `asks_left` more
    /// asks read it again; a failure that asking again cannot help (the server has no
    /// picture, or refuses it) leaves none.
    Failed { asks_left: u8 },
}

impl AvatarRead {
    /// A read that starts the asks over: the first one, a card's, a reconnect's or a change's.
    const FRESH: Self = Self::Reading {
        asks_left: ASKED_RETRIES,
    };
}

impl Default for AvatarRead {
    fn default() -> Self {
        Self::FRESH
    }
}

#[derive(Default)]
struct Entry {
    pictures: Pictures,
    used: u64,
    avatar: u64,
    read: AvatarRead,
    card: Option<u64>,
    retry_card: bool,
}

#[derive(Default)]
pub(crate) struct PictureCache {
    sessions: HashMap<AccountId, Session>,
    entries: HashMap<Whose, Entry>,
    rows: AvatarPhotos,
    next: u64,
    rgba_bytes: u64,
}

impl PictureCache {
    pub(super) fn session(&self, account: AccountId) -> Option<Session> {
        self.sessions
            .get(&account)
            .filter(|session| !session.is_closed())
            .cloned()
    }

    /// The change subscription is installed before reads start. Asks made during startup
    /// are retained until the account has its verified session.
    pub(super) fn opened(&mut self, session: Session) -> Vec<(Whose, u64, bool)> {
        let account = session.account();
        if session.is_closed() || self.session(account).is_some() {
            return Vec::new();
        }
        self.retire_closed(account);
        self.sessions.insert(account, session);
        self.entries
            .iter()
            .filter(|(whose, _)| whose.0 == account)
            .map(|(whose, entry)| (whose.clone(), entry.avatar, entry.card.is_some()))
            .collect()
    }

    pub(super) fn retire_closed(&mut self, account: AccountId) -> bool {
        if self.sessions.get(&account).is_some_and(Session::is_closed) {
            return self.closed(account);
        }
        false
    }

    /// The session worker queues retirement before it queues its replacement's opening.
    pub(super) fn closed(&mut self, account: AccountId) -> bool {
        self.sessions.remove(&account).is_some() && self.remove_account(account)
    }

    pub(super) fn photos(&self) -> AvatarPhotos {
        self.rows.clone()
    }

    pub(crate) fn get(&self, account: AccountId, user: Uuid) -> Option<&Pictures> {
        self.entries
            .get(&(account, AvatarOwner::User(user)))
            .map(|entry| &entry.pictures)
    }

    fn ticket(&mut self) -> u64 {
        self.next += 1;
        self.next
    }

    /// Advances recency on demand. The first ask starts a row read; a later one reads again
    /// only after a failed read with asks left. Returns the read's ticket and whether it is
    /// for a card's size.
    pub(super) fn ask_avatar(&mut self, whose: &Whose) -> Option<(u64, bool)> {
        self.retire_closed(whose.0);
        let ticket = self.ticket();
        if let Some(entry) = self.entries.get_mut(whose) {
            entry.used = ticket;
            let AvatarRead::Failed { asks_left } = entry.read else {
                return None;
            };
            if asks_left == 0 {
                return None;
            }
            entry.avatar = ticket;
            entry.read = AvatarRead::Reading {
                asks_left: asks_left - 1,
            };
            return Some((ticket, entry.card.is_some()));
        }
        self.entries.insert(
            whose.clone(),
            Entry {
                avatar: ticket,
                used: ticket,
                ..Entry::default()
            },
        );
        self.trim();
        Some((ticket, false))
    }

    /// Promotes a row avatar to a card. A mutation or failed profile lookup can refresh a card.
    pub(super) fn ask_card(&mut self, whose: &Whose, refresh: bool) -> Option<u64> {
        self.retire_closed(whose.0);
        let ticket = self.ticket();
        let entry = self.entries.entry(whose.clone()).or_default();
        entry.used = ticket;
        if !refresh && entry.card.is_some() && !entry.retry_card {
            return None;
        }
        entry.card = Some(ticket);
        entry.avatar = ticket;
        entry.read = AvatarRead::FRESH;
        entry.retry_card = false;
        self.trim();
        Some(ticket)
    }

    pub(super) fn card_failed(&mut self, whose: &Whose, ticket: u64) {
        if let Some(entry) = self.entries.get_mut(whose)
            && entry.card == Some(ticket)
        {
            entry.retry_card = true;
        }
    }

    /// Reserves a reread at the resolution this owner needs. Old callbacks lose authority as
    /// soon as the new request starts, including after eviction and re-add. A failure of the
    /// reread starts its asks over.
    pub(super) fn refresh(&mut self, whose: &Whose) -> Option<(u64, bool)> {
        let ticket = self.ticket();
        let entry = self.entries.get_mut(whose)?;
        entry.avatar = ticket;
        entry.read = AvatarRead::FRESH;
        Some((ticket, entry.card.is_some()))
    }

    pub(super) fn changed(
        &self,
        account: AccountId,
        source: Option<&MediaSource>,
    ) -> Vec<AvatarOwner> {
        if let Some(source) = source {
            return AvatarOwner::of_source(source)
                .filter(|owner| self.entries.contains_key(&(account, owner.clone())))
                .into_iter()
                .collect();
        }
        self.entries
            .keys()
            .filter(|(by, _)| *by == account)
            .map(|(_, owner)| owner.clone())
            .collect()
    }

    pub(super) fn retry(&self, account: AccountId) -> Vec<AvatarOwner> {
        self.entries
            .iter()
            .filter(|((by, _), entry)| {
                *by == account && matches!(entry.read, AvatarRead::Failed { .. })
            })
            .map(|((_, owner), _)| owner.clone())
            .collect()
    }

    /// Takes the result of the read under `ticket`; an older read's is dropped. A picture
    /// that did not decode is a failed read: it is not kept, so reading it again decodes it
    /// afresh (Rune hands back the same image for the same bytes while one is held).
    pub(super) fn landed_avatar(
        &mut self,
        whose: &Whose,
        ticket: u64,
        read: Result<Image, MediaError>,
    ) -> bool {
        let Some(entry) = self.entries.get_mut(whose) else {
            return false;
        };
        if entry.avatar != ticket {
            return false;
        }
        let asks_left = match entry.read {
            AvatarRead::Reading { asks_left } => asks_left,
            // Only the read under the current ticket lands, and it is still reading.
            AvatarRead::Shown | AvatarRead::Failed { .. } => return false,
        };
        let image = match read {
            Ok(image) if image.error().is_none() => {
                entry.read = AvatarRead::Shown;
                Some(image)
            }
            Ok(_) => {
                log::info!("an avatar did not decode");
                entry.read = AvatarRead::Failed { asks_left };
                None
            }
            Err(error) if error.is_permanent() => {
                entry.read = AvatarRead::Failed { asks_left: 0 };
                None
            }
            Err(error) => {
                // The SDK's media errors carry no address, path or response text.
                log::info!("an avatar did not load: {error}");
                entry.read = AvatarRead::Failed { asks_left };
                None
            }
        };
        let old = entry.pictures.rgba_bytes();
        let photo = image
            .as_ref()
            .map(|image| AvatarPhoto::new(image.pixels().clone()));
        entry.pictures.avatar = image;
        self.rgba_bytes = self.rgba_bytes - old + entry.pictures.rgba_bytes();
        let changed = self.rows.set(whose.0, whose.1.clone(), photo);
        self.trim();
        changed
    }

    pub(super) fn landed_banner(
        &mut self,
        whose: &Whose,
        ticket: u64,
        image: Option<Image>,
    ) -> bool {
        let Some(entry) = self.entries.get_mut(whose) else {
            return false;
        };
        if entry.card != Some(ticket) {
            return false;
        }
        let old = entry.pictures.rgba_bytes();
        let changed =
            entry.pictures.banner.as_ref().map(Image::id) != image.as_ref().map(Image::id);
        entry.pictures.banner = image;
        self.rgba_bytes = self.rgba_bytes - old + entry.pictures.rgba_bytes();
        self.trim();
        changed
    }

    fn trim(&mut self) {
        while self.entries.len() > MAX_ENTRIES || self.rgba_bytes > MAX_RGBA_BYTES {
            let Some((key, _)) = self.entries.iter().min_by_key(|(_, entry)| entry.used) else {
                break;
            };
            self.remove(&key.clone());
        }
    }

    fn remove(&mut self, whose: &Whose) {
        if let Some(entry) = self.entries.remove(whose) {
            self.rgba_bytes -= entry.pictures.rgba_bytes();
            self.rows.set(whose.0, whose.1.clone(), None);
        }
    }

    pub(super) fn remove_account(&mut self, account: AccountId) -> bool {
        let owners = self.changed(account, None);
        for owner in &owners {
            self.remove(&(account, owner.clone()));
        }
        !owners.is_empty()
    }

    pub(super) fn retain_accounts(&mut self, keep: impl Fn(AccountId) -> bool) {
        // A registry view can lag the session watcher. Only close the session slot when its
        // actual owner is closed. Pending reads and cached pixels follow the saved accounts.
        let gone: Vec<_> = self
            .entries
            .keys()
            .filter(|(by, _)| !keep(*by))
            .cloned()
            .collect();
        for whose in gone {
            self.remove(&whose);
        }
    }

    #[cfg(test)]
    pub(crate) fn read_for_test(&mut self, account: AccountId, user: Uuid, pictures: Pictures) {
        let whose = (account, AvatarOwner::User(user));
        let ticket = self.ask_card(&whose, true).unwrap();
        self.landed_avatar(
            &whose,
            ticket,
            pictures.avatar.ok_or(MediaError::Unavailable),
        );
        self.landed_banner(&whose, ticket, pictures.banner);
    }
}

#[cfg(test)]
#[path = "picture_workload.rs"]
mod workload;

#[cfg(test)]
#[path = "pictures_tests.rs"]
mod tests;
