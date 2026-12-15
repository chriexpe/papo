//! Which avatars this launch has already fetched, so the SDK refetches each one once per launch
//! and consumers keep no refresh bookkeeping of their own. A launch is the media store's life.
//!
//! Owns only that record. The fetch is `service`'s; the server icon needs none, since the
//! server's metadata read keeps it.

use super::{MediaSource, index};
use crate::{AccountId, Generation};
use std::{
    collections::HashMap,
    sync::{Arc, Mutex, PoisonError},
    time::{Duration, Instant},
};

/// Bounded TTL for authoritatively absent avatars (HTTP 404/410) within a connection generation.
const ABSENT_TTL: Duration = Duration::from_secs(600);
const MAX_ABSENT_ENTRIES: usize = 2048;

/// Whether `source` changes without changing its key and is refetched once per launch.
pub(super) fn per_launch(source: &MediaSource) -> bool {
    matches!(
        source,
        MediaSource::UserAvatar { .. } | MediaSource::WebhookAvatar { .. }
    )
}

/// Account and representation, as the media index keys them.
type Key = (Vec<u8>, Vec<u8>);

/// How this launch's fetch of one avatar went.
#[derive(Clone, Copy)]
enum Fetched {
    /// Fetched, or being fetched: not again this launch.
    Yes,
    /// It failed on this connection without saying the picture is gone: the next connection
    /// tries again, not every read on this one.
    FailedOn(Generation),
    /// The server authoritatively reported no avatar (404/410) or profile absence on `generation`;
    /// valid only until `expires_at` or invalidation/reconnect.
    Absent {
        generation: Generation,
        expires_at: Instant,
    },
}

/// The avatars fetched this launch, by account.
#[derive(Clone, Default)]
pub(super) struct Refreshes(Arc<Mutex<HashMap<Key, Fetched>>>);

impl Refreshes {
    fn key(account: AccountId, source: &MediaSource) -> Option<Key> {
        per_launch(source)
            .then(|| index::source_key(source).ok())
            .flatten()
            .map(|source| (index::account_key(account), source))
    }

    /// Records that this launch fetches `source` for `account` on connection `generation`.
    /// False when it already did, when it failed on this same connection, or when `source` is
    /// not refetched per launch.
    pub(super) fn claim(
        &self,
        account: AccountId,
        generation: Generation,
        source: &MediaSource,
    ) -> bool {
        let Some(key) = Self::key(account, source) else {
            return false;
        };
        let now = Instant::now();
        let mut fetched = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        let free = match fetched.get(&key) {
            None => true,
            Some(Fetched::FailedOn(failed)) => *failed != generation,
            Some(Fetched::Absent {
                generation: absent_gen,
                expires_at,
            }) => *absent_gen != generation || now >= *expires_at,
            Some(Fetched::Yes) => false,
        };
        if free {
            fetched.insert(key, Fetched::Yes);
        }
        free
    }

    /// The fetch on `generation` failed without saying the picture is gone: the next
    /// connection tries again.
    pub(super) fn failed(&self, account: AccountId, generation: Generation, source: &MediaSource) {
        if let Some(key) = Self::key(account, source) {
            self.0
                .lock()
                .unwrap_or_else(PoisonError::into_inner)
                .insert(key, Fetched::FailedOn(generation));
        }
    }

    /// Records authoritative absence (404/410 or profile without avatar) for `source` on
    /// `generation`, bounded in size and time.
    pub(super) fn mark_absent(
        &self,
        account: AccountId,
        generation: Generation,
        source: &MediaSource,
    ) {
        let Some(key) = Self::key(account, source) else {
            return;
        };
        let now = Instant::now();
        let mut fetched = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        if fetched.len() >= MAX_ABSENT_ENTRIES && !fetched.contains_key(&key) {
            fetched.retain(|_, state| match state {
                Fetched::Absent { expires_at, .. } => *expires_at > now,
                _ => true,
            });
            if fetched.len() >= MAX_ABSENT_ENTRIES
                && let Some(evict) = fetched
                    .iter()
                    .find_map(|(k, v)| matches!(v, Fetched::Absent { .. }).then(|| k.clone()))
            {
                fetched.remove(&evict);
            }
        }
        fetched.insert(
            key,
            Fetched::Absent {
                generation,
                expires_at: now + ABSENT_TTL,
            },
        );
    }

    /// Whether `source` was authoritatively reported absent on `generation` and has not expired.
    pub(super) fn is_absent(
        &self,
        account: AccountId,
        generation: Generation,
        source: &MediaSource,
    ) -> bool {
        let Some(key) = Self::key(account, source) else {
            return false;
        };
        let now = Instant::now();
        let mut fetched = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        match fetched.get(&key) {
            Some(Fetched::Absent {
                generation: absent_gen,
                expires_at,
            }) if *absent_gen == generation && now < *expires_at => true,
            Some(Fetched::Absent { .. }) => {
                fetched.remove(&key);
                false
            }
            _ => false,
        }
    }

    /// Clears any cached absence for `source` (on avatar update, grant, or invalidation).
    pub(super) fn clear_absent(&self, account: AccountId, source: &MediaSource) {
        if let Some(key) = Self::key(account, source) {
            let mut fetched = self.0.lock().unwrap_or_else(PoisonError::into_inner);
            if matches!(fetched.get(&key), Some(Fetched::Absent { .. })) {
                fetched.remove(&key);
            }
        }
    }

    /// Clears all cached refresh/absence entries for `account` (on cache clear or account removal).
    pub(super) fn clear_account(&self, account: AccountId) {
        let prefix = index::account_key(account);
        self.0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .retain(|(acct, _), _| *acct != prefix);
    }
}
