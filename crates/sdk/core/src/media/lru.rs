//! Coalesced, best-effort media recency updates. Grants and eviction share the flush lock.
use super::{MediaError, MediaStore, WorkerError};
use rusqlite::params;
use std::{collections::HashMap, sync::PoisonError, time::Duration};

/// Unique digest count that wakes a scheduled LRU flush immediately.
const PENDING_FLUSH_THRESHOLD: usize = 32;
/// Hard cap on coalesced pending touches so one flush never exceeds the storage worker's 500-row
/// transaction budget.
const MAX_PENDING_TOUCHES: usize = 256;
/// Debounce window for coalescing cache-hit LRU metadata writes into one SQLite transaction.
const PENDING_FLUSH_DELAY: Duration = Duration::from_millis(500);

/// Bounded, already-coalesced `last_used` touches waiting for one batch write.
#[derive(Default)]
pub(super) struct PendingUpdates {
    /// Latest monotonic access sequence per digest (unique digests, capped at `MAX_PENDING_TOUCHES`).
    touches: HashMap<[u8; 32], u64>,
    next_seq: u64,
    /// Whether a background flush task is currently scheduled or running.
    scheduled: bool,
    #[cfg(test)]
    attempts: usize,
}

impl MediaStore {
    pub(super) fn drain_pending_touches(&self) -> Vec<([u8; 32], u64)> {
        let mut ordered: Vec<([u8; 32], u64)> = {
            let mut pending = self
                .pending_updates
                .lock()
                .unwrap_or_else(PoisonError::into_inner);
            if pending.touches.is_empty() {
                return Vec::new();
            }
            pending.touches.drain().collect()
        };
        ordered.sort_unstable_by_key(|(_, seq)| *seq);
        ordered
    }

    fn remerge_pending_touches(&self, failed: Vec<([u8; 32], u64)>) {
        let mut pending = self
            .pending_updates
            .lock()
            .unwrap_or_else(PoisonError::into_inner);
        for (digest, seq) in failed.into_iter().rev() {
            if pending.touches.len() >= MAX_PENDING_TOUCHES
                && !pending.touches.contains_key(&digest)
            {
                break;
            }
            pending
                .touches
                .entry(digest)
                .and_modify(|existing| {
                    if seq > *existing {
                        *existing = seq;
                    }
                })
                .or_insert(seq);
        }
    }

    /// Records a cache-hit LRU touch into the bounded, already-coalesced pending map, waking any
    /// scheduled debounce timer immediately once `PENDING_FLUSH_THRESHOLD` unique digests queue up.
    pub(super) fn touch(&self, digest: [u8; 32]) {
        if self.flush_cancel.is_cancelled() {
            return;
        }
        // A retained media stream can outlive its executor. Recency is best effort.
        let Ok(runtime) = tokio::runtime::Handle::try_current() else {
            return;
        };
        let (spawn_task, wake_now) = {
            let mut pending = self
                .pending_updates
                .lock()
                .unwrap_or_else(PoisonError::into_inner);
            pending.next_seq = pending.next_seq.wrapping_add(1);
            let seq = pending.next_seq;
            if !pending.touches.contains_key(&digest)
                && pending.touches.len() >= MAX_PENDING_TOUCHES
            {
                // Bounded capacity: drop the oldest pending touch to stay well below the storage
                // worker's 500-row transaction budget.
                if let Some(oldest) = pending
                    .touches
                    .iter()
                    .min_by_key(|(_, s)| **s)
                    .map(|(k, _)| *k)
                {
                    pending.touches.remove(&oldest);
                }
            }
            pending.touches.insert(digest, seq);
            let urgent = pending.touches.len() >= PENDING_FLUSH_THRESHOLD;
            if pending.scheduled {
                (false, urgent)
            } else {
                pending.scheduled = true;
                (true, urgent)
            }
        };
        if spawn_task {
            runtime.spawn(self.clone().flush_task());
        } else if wake_now {
            self.pending_notify.notify_one();
        }
    }

    /// A failed batch is requeued, so the threshold must not bypass its backoff. After
    /// three retries discard stale recency metadata and let a later hit start a new batch.
    async fn flush_task(self) {
        let mut failures = 0;
        loop {
            let urgent = {
                let mut pending = self
                    .pending_updates
                    .lock()
                    .unwrap_or_else(PoisonError::into_inner);
                if failures > 3 || self.flush_cancel.is_cancelled() {
                    pending.touches.clear();
                }
                if pending.touches.is_empty() {
                    pending.scheduled = false;
                    return;
                }
                pending.touches.len() >= PENDING_FLUSH_THRESHOLD
            };
            let wait = async {
                if failures > 0 {
                    tokio::time::sleep(PENDING_FLUSH_DELAY * (1 << (failures - 1))).await;
                } else if !urgent {
                    tokio::select! {
                        () = self.pending_notify.notified() => {}
                        () = tokio::time::sleep(PENDING_FLUSH_DELAY) => {}
                    }
                }
            };
            tokio::select! {
                biased;
                () = self.flush_cancel.cancelled() => continue,
                () = wait => {}
            }
            let result = self.flush_pending_updates().await;
            #[cfg(test)]
            {
                self.pending_updates.lock().unwrap().attempts += 1;
            }
            match result {
                Ok(()) => failures = 0,
                Err(MediaError::Storage(
                    WorkerError::AdmissionClosed
                    | WorkerError::DatabaseClosed
                    | WorkerError::WorkerStopped
                    | WorkerError::ShutdownDeadline,
                )) => {
                    self.flush_cancel.cancel();
                }
                Err(error) => {
                    failures += 1;
                    log::warn!("deferred media LRU flush failed: {error}");
                }
            }
        }
    }

    pub(super) async fn flush_pending_locked(
        &self,
        _flush: &tokio::sync::MutexGuard<'_, ()>,
    ) -> Result<(), MediaError> {
        let ordered = self.drain_pending_touches();
        if ordered.is_empty() {
            return Ok(());
        }
        let digests: Vec<[u8; 32]> = ordered.iter().map(|(d, _)| *d).collect();
        let result = self
            .writer
            .cache_write(move |tx| -> Result<(), MediaError> {
                let mut order: i64 =
                    tx.query_row("SELECT coalesce(max(last_used),0) FROM files", [], |row| {
                        row.get(0)
                    })?;
                let mut stmt =
                    tx.prepare("UPDATE files SET last_used=MAX(last_used,?1) WHERE digest=?2")?;
                for digest in digests {
                    order = order.saturating_add(1);
                    stmt.execute(params![order, digest.as_slice()])?;
                }
                Ok(())
            })
            .await;
        if let Err(error) = result {
            self.remerge_pending_touches(ordered);
            return Err(error);
        }
        Ok(())
    }

    /// Flushes all coalesced `last_used` touches in one bounded SQLite transaction, serialized by
    /// `flush_lock` so `evict_one` never selects a victim while a background flush is uncommitted.
    pub(super) async fn flush_pending_updates(&self) -> Result<(), MediaError> {
        let flush = self.flush_lock.lock().await;
        self.flush_pending_locked(&flush).await
    }
}

#[cfg(test)]
mod tests {
    //! A real SQLite trigger rejects every touch while virtual time controls retry admission.
    use super::*;
    use crate::storage_tests::Fixture;

    async fn wait_for_attempt(store: &MediaStore, expected: usize) {
        while store.pending_updates.lock().unwrap().attempts < expected {
            tokio::task::yield_now().await;
        }
    }

    #[test]
    fn persistent_failure_backs_off_despite_urgent_hits_and_stops_after_three_retries() {
        let fixture = Fixture::new();
        let store = MediaStore::new(fixture.storage()).unwrap();
        fixture.runtime().block_on(async {
            tokio::time::pause();
            store
                .writer
                .cache_write(|tx| -> Result<(), MediaError> {
                    tx.execute(
                        "INSERT INTO files(digest,last_used) VALUES(?1,1)",
                        [[0_u8; 32].as_slice()],
                    )?;
                    Ok(())
                })
                .await
                .unwrap();
            // The SDK authorizer disallows schema changes in a cache transaction.
            rusqlite::Connection::open(fixture.root().media_index())
                .unwrap()
                .execute_batch(
                    "CREATE TRIGGER fail_lru BEFORE UPDATE ON files
                                BEGIN SELECT RAISE(ABORT,'fault'); END;",
                )
                .unwrap();
            for i in 0_u32..300 {
                let mut digest = [0; 32];
                digest[..4].copy_from_slice(&i.to_le_bytes());
                store.touch(digest);
            }
            store.touch([0; 32]);
            assert_eq!(
                store.pending_updates.lock().unwrap().touches.len(),
                MAX_PENDING_TOUCHES
            );
            for (attempt, delay_ms) in [(1, 500), (2, 1000), (3, 2000)] {
                wait_for_attempt(&store, attempt).await;
                store.touch([0; 32]);
                tokio::time::advance(Duration::from_millis(delay_ms - 1)).await;
                tokio::task::yield_now().await;
                assert_eq!(store.pending_updates.lock().unwrap().attempts, attempt);
                tokio::time::advance(Duration::from_millis(2)).await;
            }
            wait_for_attempt(&store, 4).await;
            let pending = store.pending_updates.lock().unwrap();
            assert!(!pending.scheduled);
            assert_eq!(pending.touches.len(), 0);
        });
    }

    #[test]
    fn shutdown_cancels_debounce_without_starting_another_write() {
        let fixture = Fixture::new();
        let store = MediaStore::new(fixture.storage()).unwrap();
        fixture.runtime().block_on(async {
            tokio::time::pause();
            store.touch([1; 32]);
            tokio::task::yield_now().await;
            store.flush_cancel.cancel();
            tokio::task::yield_now().await;
            store.touch([2; 32]);
            let pending = store.pending_updates.lock().unwrap();
            assert!(!pending.scheduled);
            assert_eq!((pending.attempts, pending.touches.len()), (0, 0));
        });
    }
}
