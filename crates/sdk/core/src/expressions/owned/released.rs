//! The owned GIFs a session took out of the favorites, each kept captured (its bytes pinned),
//! so starring one again by its identity restores the same GIF.
//! Durable references stay in `references`; this hold is memory only and ends with the session.

use super::Origin;
use crate::Uuid;
use std::{
    collections::VecDeque,
    sync::{Mutex, MutexGuard, PoisonError},
};

/// How many released owned GIFs a session keeps captured; a newer release pushes out the oldest.
const MAX_RELEASED: usize = 32;
/// How many encoded bytes the held captures may pin together; a newer release pushes out the
/// oldest until it fits, and a capture larger than this alone is not held.
const MAX_RELEASED_BYTES: u64 = 256 * 1024 * 1024;

/// Captured origins, the most recently released last. Each holds its own pin and session token,
/// which is what lets `persistence::install` publish its row again once no reference is left.
#[derive(Default)]
pub(crate) struct Released(Mutex<VecDeque<Origin>>);

impl Released {
    /// Keeps `origin`, a live capture, as the most recently released, letting go of the oldest
    /// until both the count and the byte bound hold. A capture whose session already stopped,
    /// or one larger than the byte bound alone, is let go at once.
    pub(crate) fn hold(&self, origin: Origin) {
        let let_go = {
            let mut held = self.lock();
            // Checked under the lock: `clear` runs after the session's token is cancelled, so a
            // release racing the stop is either refused here or cleared there.
            let live = origin
                .captured_session
                .as_ref()
                .is_some_and(|session| !session.is_cancelled());
            let fits = origin.gif.size_bytes <= MAX_RELEASED_BYTES;
            if live && fits {
                let mut let_go = Vec::new();
                let earlier = held.iter().position(|kept| kept.gif.id == origin.gif.id);
                if let Some(earlier) = earlier {
                    let_go.extend(held.remove(earlier));
                }
                // Ends at the latest with nothing held, where the new capture fits both bounds.
                while held.len() >= MAX_RELEASED
                    || held_bytes(&held).saturating_add(origin.gif.size_bytes) > MAX_RELEASED_BYTES
                {
                    let_go.extend(held.pop_front());
                }
                held.push_back(origin);
                let_go
            } else {
                vec![origin]
            }
        };
        // Unpinning takes the media pins' own lock, so it happens after this one is released.
        drop(let_go);
    }

    /// The held capture of owned GIF `id`, still held until it is published again.
    pub(crate) fn by_id(&self, id: Uuid) -> Option<Origin> {
        self.lock().iter().find(|kept| kept.gif.id == id).cloned()
    }

    /// Lets go of owned GIF `id`: a durable reference holds it again.
    pub(crate) fn forget(&self, id: Uuid) {
        let forgotten = {
            let mut held = self.lock();
            let position = held.iter().position(|kept| kept.gif.id == id);
            position.and_then(|position| held.remove(position))
        };
        drop(forgotten);
    }

    /// Lets go of every capture of these exact bytes: a durable favorite holds them again,
    /// so restoring an older identity would only make a second favorite of the same GIF.
    pub(crate) fn forget_digest(&self, digest: &[u8; 32]) {
        let forgotten = {
            let mut held = self.lock();
            let (forgotten, kept): (VecDeque<_>, VecDeque<_>) = std::mem::take(&mut *held)
                .into_iter()
                .partition(|origin| origin.digest == *digest);
            *held = kept;
            forgotten
        };
        drop(forgotten);
    }

    /// Lets go of every capture. The session's token is cancelled first.
    pub(crate) fn clear(&self) {
        let cleared = std::mem::take(&mut *self.lock());
        drop(cleared);
    }

    fn lock(&self) -> MutexGuard<'_, VecDeque<Origin>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// The encoded bytes `held` pins, each capture counted at its full size.
fn held_bytes(held: &VecDeque<Origin>) -> u64 {
    held.iter()
        .map(|kept| kept.gif.size_bytes)
        .fold(0, u64::saturating_add)
}
