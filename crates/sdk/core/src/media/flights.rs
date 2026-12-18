//! One download per account, connection generation and representation at a time (a flight).
//! A request for a representation already downloading waits on that flight instead of starting
//! another, and gets the same outcome. The registration is also the fence against stale bytes:
//! every invalidation (a denial, damaged content, a cleared account, a changed picture) ends the
//! registrations it concerns while it holds the media gate, and a flight stores its bytes only
//! if, under that same gate, it is still registered. A flight gives up waiting for admission or
//! downloading once no request waits on it; storing what it downloaded is never cut short.
//!
//! Owns only who waits on which download. The download, admission and reference commit
//! belong to `transfer`.

use super::{MediaData, MediaError, MediaSource, index};
use crate::{AccountId, Generation};
use std::{
    collections::HashMap,
    sync::{Arc, Mutex, MutexGuard, PoisonError},
};
use tokio::sync::watch;

/// What the requests waiting on a flight see.
#[derive(Clone)]
pub(super) enum Landing {
    /// Still downloading.
    Pending,
    /// The download ended with this outcome.
    Landed(Result<MediaData, MediaError>),
    /// A shared relay read. Each waiter selects its own representation.
    Card(Arc<super::relay::Card<MediaData>>),
    /// Invalidated, or let go, before it landed: the request looks again (the disk, else a new
    /// flight).
    Retry,
}

/// A save may share a relay answer without granting new cache access.
/// A foreground display joining it wants the usual cache entry.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Demand {
    Refresh,
    Save,
    Display,
}

/// Account, generation and representation, as the media index keys them.
type Key = (Vec<u8>, Generation, Vec<u8>);

struct Registration {
    id: u64,
    account: AccountId,
    source: MediaSource,
    landing: watch::Sender<Landing>,
    demand: watch::Sender<Demand>,
}

#[derive(Default)]
struct Registered {
    last_id: u64,
    flights: HashMap<Key, Registration>,
}

/// The registered flights of one client.
#[derive(Clone, Default)]
pub(super) struct Flights(Arc<Mutex<Registered>>);

/// A request's place in a flight.
pub(super) enum Joined {
    /// No flight was running: this request starts one, which its caller must download.
    Started(Flight, watch::Receiver<Landing>),
    /// A flight is running: this request waits on it.
    Waiting(watch::Receiver<Landing>),
}

/// The downloading side of one registration. Dropping it without [`Flight::land`] tells every
/// waiter to look again.
pub(super) struct Flight {
    flights: Flights,
    key: Key,
    id: u64,
    landing: watch::Sender<Landing>,
    demand: watch::Receiver<Demand>,
}

impl Flights {
    fn lock(&self) -> MutexGuard<'_, Registered> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Joins the flight for `source` as `account` sees it at `generation`, or registers one.
    /// A display join promotes a background refresh or save immediately.
    /// # Errors
    /// Returns invalid data when `source` cannot be keyed.
    pub(super) fn join_for(
        &self,
        account: AccountId,
        generation: Generation,
        source: &MediaSource,
        demand: Demand,
    ) -> Result<Joined, MediaError> {
        // Only the network key is shared. Disk references remain distinct.
        let image = match source {
            MediaSource::EmbedAvatar { .. } => source.companion(),
            _ => None,
        };
        let key = (
            index::account_key(account),
            generation,
            index::source_key(image.as_ref().unwrap_or(source))?,
        );
        let mut registered = self.lock();
        if let Some(registration) = registered.flights.get(&key) {
            if demand == Demand::Display {
                registration.demand.send_if_modified(|current| {
                    let changed = *current != Demand::Display;
                    *current = Demand::Display;
                    changed
                });
            }
            return Ok(Joined::Waiting(registration.landing.subscribe()));
        }
        registered.last_id += 1;
        let id = registered.last_id;
        let (landing, waiting) = watch::channel(Landing::Pending);
        let (tx, rx) = watch::channel(demand);
        registered.flights.insert(
            key.clone(),
            Registration {
                id,
                account,
                source: source.clone(),
                landing: landing.clone(),
                demand: tx,
            },
        );
        Ok(Joined::Started(
            Flight {
                flights: self.clone(),
                key,
                id,
                landing,
                demand: rx,
            },
            waiting,
        ))
    }

    /// Joins as a foreground reader of a stream or attachment.
    /// # Errors
    /// Returns invalid data when `source` cannot be keyed.
    pub(super) fn join(
        &self,
        account: AccountId,
        generation: Generation,
        source: &MediaSource,
    ) -> Result<Joined, MediaError> {
        self.join_for(account, generation, source, Demand::Display)
    }

    /// Ends `account`'s registrations whose representation `ended` names, at every generation;
    /// their waiters look again, and their downloads store nothing. Call it under the media
    /// gate, with the change it fences.
    pub(super) fn end(&self, account: AccountId, ended: impl Fn(&MediaSource) -> bool) {
        self.lock().flights.retain(|_, registration| {
            let keep = registration.account != account
                || !(ended(&registration.source)
                    || registration.source.companion().as_ref().is_some_and(&ended));
            if !keep {
                registration.landing.send_replace(Landing::Retry);
            }
            keep
        });
    }
}

impl Flight {
    /// Whether any foreground caller wants this flight.
    pub(super) fn is_foreground(&self) -> bool {
        *self.demand.borrow() != Demand::Refresh
    }

    pub(super) fn save_only(&self) -> bool {
        *self.demand.borrow() == Demand::Save
    }

    /// Resolves once a foreground caller joins this background flight.
    pub(super) async fn promoted_to_foreground(&self) {
        let mut rx = self.demand.clone();
        while *rx.borrow_and_update() == Demand::Refresh {
            if rx.changed().await.is_err() {
                std::future::pending::<()>().await;
            }
        }
    }

    /// Whether this flight is still registered: its bytes may be stored. Ask under the media
    /// gate and land before releasing it, so no invalidation falls between.
    pub(super) fn is_current(&self) -> bool {
        self.flights
            .lock()
            .flights
            .get(&self.key)
            .is_some_and(|registration| registration.id == self.id)
    }

    /// Resolves once no request waits on this flight, ending its registration then; a request
    /// that joins meanwhile keeps it going.
    pub(super) async fn unwanted(&self) {
        loop {
            self.landing.closed().await;
            let mut registered = self.flights.lock();
            if self.landing.receiver_count() == 0 {
                Self::unregister(&mut registered, &self.key, self.id);
                return;
            }
        }
    }

    /// Hands `outcome` to every waiter and ends the registration. A flight already ended by an
    /// invalidation lands nothing: its waiters were told to look again.
    pub(super) fn land(self, outcome: Result<MediaData, MediaError>) {
        self.finish(Landing::Landed(outcome));
    }

    pub(super) fn land_card(self, card: super::relay::Card<MediaData>) {
        self.finish(Landing::Card(Arc::new(card)));
    }

    fn finish(self, landing: Landing) {
        let mut registered = self.flights.lock();
        if Self::unregister(&mut registered, &self.key, self.id) {
            self.landing.send_replace(landing);
        }
    }

    fn unregister(registered: &mut Registered, key: &Key, id: u64) -> bool {
        let current = registered
            .flights
            .get(key)
            .is_some_and(|registration| registration.id == id);
        if current {
            registered.flights.remove(key);
        }
        current
    }
}

impl Drop for Flight {
    fn drop(&mut self) {
        let mut registered = self.flights.lock();
        if Self::unregister(&mut registered, &self.key, self.id) {
            self.landing.send_replace(Landing::Retry);
        }
    }
}

/// What the flight `waiting` watches ends with: its outcome, or none when the request should
/// look again.
pub(super) async fn landed(
    mut waiting: watch::Receiver<Landing>,
    source: &MediaSource,
) -> Option<Result<MediaData, MediaError>> {
    loop {
        match &*waiting.borrow_and_update() {
            Landing::Pending => {}
            Landing::Landed(outcome) => return Some(outcome.clone()),
            Landing::Card(card) => return Some(card.for_source(source)),
            Landing::Retry => return None,
        }
        if waiting.changed().await.is_err() {
            return None;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Uuid;

    #[tokio::test]
    async fn a_display_joining_a_save_keeps_the_relay_alive_and_each_part_is_fenced() {
        let flights = Flights::default();
        let account = AccountId::new(crate::storage_tests::address(1).id(), Uuid::from_u128(1));
        let generation = Generation(1);
        let image = MediaSource::EmbedImage {
            embed: Uuid::from_u128(5),
            revision: "v1".into(),
        };
        let avatar = image.companion().unwrap();
        let Joined::Started(flight, save) = flights
            .join_for(account, generation, &image, Demand::Save)
            .unwrap()
        else {
            panic!("a save starts this request");
        };
        assert!(flight.save_only());
        let Joined::Waiting(reader) = flights.join(account, generation, &avatar).unwrap() else {
            panic!("both fields use the same request");
        };
        drop(save);
        assert!(!flight.save_only());
        assert!(futures_util::poll!(Box::pin(flight.unwanted())).is_pending());
        flights.end(account, |source| *source == avatar);
        assert!(!flight.is_current());
        assert!(landed(reader, &avatar).await.is_none());
    }
}
