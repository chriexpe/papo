//! Which avatars this launch has already fetched, so the SDK refetches each one once per launch
//! and consumers keep no refresh bookkeeping of their own. A launch is the media store's life.
//!
//! Owns only that record and a strictly bounded negative cache for authoritatively absent avatars
//! (HTTP 404/410). The fetch itself is `service`'s; the server icon needs none, since the server's
//! metadata read keeps it.

use super::{MediaSource, index};
use crate::{AccountId, Generation};
use std::{
    collections::HashMap,
    sync::{Arc, Mutex, PoisonError},
    time::{Duration, Instant},
};

/// Bounded TTL for authoritatively absent avatars (HTTP 404/410) within a connection generation.
const ABSENT_TTL: Duration = Duration::from_secs(600);
pub(super) const MAX_ABSENT_ENTRIES: usize = 2048;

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
}

/// Authoritative absence entry, tracked separately from `claimed` so `MAX_ABSENT_ENTRIES` is
/// enforced deterministically even when `claim()` inserted the key first.
#[derive(Clone, Copy)]
struct AbsentEntry {
    generation: Generation,
    expires_at: Instant,
    seq: u64,
}

#[derive(Default)]
struct State {
    claimed: HashMap<Key, Fetched>,
    absent: HashMap<Key, AbsentEntry>,
    next_seq: u64,
}

/// The avatars fetched this launch, by account, plus bounded negative absence entries.
#[derive(Clone, Default)]
pub(super) struct Refreshes(Arc<Mutex<State>>);

impl Refreshes {
    fn key(account: AccountId, source: &MediaSource) -> Option<Key> {
        per_launch(source)
            .then(|| index::source_key(source).ok())
            .flatten()
            .map(|source| (index::account_key(account), source))
    }

    /// Records that this launch fetches `source` for `account` on connection `generation`.
    /// False when it already did, when it failed on this same connection, when an unexpired
    /// authoritative absence covers this generation, or when `source` is not refetched per launch.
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
        let mut state = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(entry) = state.absent.get(&key) {
            if entry.generation == generation && now < entry.expires_at {
                return false;
            }
            state.absent.remove(&key);
        }
        let free = match state.claimed.get(&key) {
            None => true,
            Some(Fetched::FailedOn(failed)) => *failed != generation,
            Some(Fetched::Yes) => false,
        };
        if free {
            state.claimed.insert(key, Fetched::Yes);
        }
        free
    }

    /// The fetch on `generation` failed without saying the picture is gone: the next
    /// connection tries again.
    pub(super) fn failed(&self, account: AccountId, generation: Generation, source: &MediaSource) {
        if let Some(key) = Self::key(account, source) {
            let mut state = self.0.lock().unwrap_or_else(PoisonError::into_inner);
            state.absent.remove(&key);
            state.claimed.insert(key, Fetched::FailedOn(generation));
        }
    }

    /// Records authoritative absence (HTTP 404/410) for `source` on `generation`, strictly
    /// enforcing `MAX_ABSENT_ENTRIES` regardless of whether `claim()` already saw `key`.
    pub(super) fn mark_absent(
        &self,
        account: AccountId,
        generation: Generation,
        source: &MediaSource,
    ) {
        self.mark_absent_at(account, generation, source, Instant::now());
    }

    fn mark_absent_at(
        &self,
        account: AccountId,
        generation: Generation,
        source: &MediaSource,
        now: Instant,
    ) {
        let Some(key) = Self::key(account, source) else {
            return;
        };
        let mut state = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        state.claimed.remove(&key);
        if !state.absent.contains_key(&key) && state.absent.len() >= MAX_ABSENT_ENTRIES {
            state.absent.retain(|_, entry| entry.expires_at > now);
            while state.absent.len() >= MAX_ABSENT_ENTRIES {
                let Some(oldest) = state
                    .absent
                    .iter()
                    .min_by_key(|(_, entry)| entry.seq)
                    .map(|(k, _)| k.clone())
                else {
                    break;
                };
                state.absent.remove(&oldest);
            }
        }
        state.next_seq = state.next_seq.wrapping_add(1);
        let seq = state.next_seq;
        state.absent.insert(
            key,
            AbsentEntry {
                generation,
                expires_at: now + ABSENT_TTL,
                seq,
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
        self.is_absent_at(account, generation, source, Instant::now())
    }

    fn is_absent_at(
        &self,
        account: AccountId,
        generation: Generation,
        source: &MediaSource,
        now: Instant,
    ) -> bool {
        let Some(key) = Self::key(account, source) else {
            return false;
        };
        let mut state = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        match state.absent.get(&key) {
            Some(entry) if entry.generation == generation && now < entry.expires_at => true,
            Some(_) => {
                state.absent.remove(&key);
                false
            }
            None => false,
        }
    }

    /// Clears any cached absence (and launch claim so an updated avatar is re-fetched) for `source`.
    pub(super) fn clear_absent(&self, account: AccountId, source: &MediaSource) {
        if let Some(key) = Self::key(account, source) {
            let mut state = self.0.lock().unwrap_or_else(PoisonError::into_inner);
            state.absent.remove(&key);
        }
    }

    /// Clears all cached refresh/absence entries for `account` (on cache clear or account removal).
    pub(super) fn clear_account(&self, account: AccountId) {
        let prefix = index::account_key(account);
        let mut state = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        state.claimed.retain(|(acct, _), _| *acct != prefix);
        state.absent.retain(|(acct, _), _| *acct != prefix);
    }

    #[cfg(test)]
    fn absent_len(&self) -> usize {
        self.0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .absent
            .len()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Uuid;

    fn account(n: u128) -> AccountId {
        crate::storage_tests::account(&crate::storage_tests::address(1), n)
    }

    #[test]
    fn negative_cache_enforces_bound_even_after_claim_and_handles_ttl_reconnect_and_clear() {
        let refreshes = Refreshes::default();
        let acct = account(1);
        let gen1 = Generation(1);
        let gen2 = Generation(2);
        let start = Instant::now();

        // Simulate the real fetch path: claim() runs BEFORE mark_absent().
        for i in 0..(MAX_ABSENT_ENTRIES + 64) {
            let src = MediaSource::UserAvatar {
                user: Uuid::from_u128(i as u128 + 100),
            };
            assert!(refreshes.claim(acct, gen1, &src));
            refreshes.mark_absent_at(acct, gen1, &src, start);
        }
        assert_eq!(refreshes.absent_len(), MAX_ABSENT_ENTRIES);
        // Oldest entries (0..64) were evicted; newest entry is retained.
        let oldest = MediaSource::UserAvatar {
            user: Uuid::from_u128(100),
        };
        let newest = MediaSource::UserAvatar {
            user: Uuid::from_u128((MAX_ABSENT_ENTRIES + 63) as u128 + 100),
        };
        assert!(!refreshes.is_absent_at(acct, gen1, &oldest, start));
        assert!(refreshes.is_absent_at(acct, gen1, &newest, start));

        // TTL expiration clears absence.
        assert!(!refreshes.is_absent_at(
            acct,
            gen1,
            &newest,
            start + ABSENT_TTL + Duration::from_secs(1)
        ));

        // Reconnect (gen2) invalidates gen1 absence.
        let mid = MediaSource::UserAvatar {
            user: Uuid::from_u128(500),
        };
        assert!(refreshes.is_absent_at(acct, gen1, &mid, start));
        assert!(!refreshes.is_absent_at(acct, gen2, &mid, start));

        // Account removal clears everything for that account.
        refreshes.clear_account(acct);
        assert_eq!(refreshes.absent_len(), 0);
    }
}
