//! Rebuildable reference grants and physical-file LRU; network authorization belongs to `MediaService`.

use super::{MediaError, MediaSource, MediaStore};
use crate::{AccountId, Session, storage_worker::WorkerError};
use rusqlite::{OptionalExtension, Transaction, params};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    sync::{Arc, PoisonError},
    time::Duration,
};

mod schema;
pub(super) use schema::initialize;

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
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Reference {
    pub digest: [u8; 32],
    pub content_type: Option<String>,
    #[serde(default)]
    pub range: Option<super::MediaRange>,
}

pub(super) fn account_key(account: AccountId) -> Vec<u8> {
    [
        account.server().as_bytes().as_slice(),
        account.user().as_bytes().as_slice(),
    ]
    .concat()
}

pub(super) fn source_key(source: &MediaSource) -> Result<Vec<u8>, MediaError> {
    serde_json::to_vec(source).map_err(|_| MediaError::InvalidData)
}

/// Shared SQL upsert for a single file + account reference grant used by both single and batched
/// grants. Returns `true` when the account's reference changed.
fn upsert_file_and_ref(
    tx: &Transaction<'_>,
    account: &[u8],
    source_bytes: &[u8],
    digest: &[u8; 32],
    metadata: &[u8],
    video_bytes: Option<i64>,
    order: i64,
) -> Result<bool, MediaError> {
    tx.execute(
        "INSERT INTO files(digest,last_used,video_bytes)
         VALUES(?1,?2,?3)
         ON CONFLICT(digest)
         DO UPDATE SET last_used=MAX(files.last_used,excluded.last_used)",
        params![digest.as_slice(), order, video_bytes],
    )?;
    let previous: Option<Vec<u8>> = tx
        .query_row(
            "SELECT digest FROM refs WHERE account=?1 AND source=?2",
            params![account, source_bytes],
            |row| row.get(0),
        )
        .optional()?;
    // The same bytes again leave the reference (and a read checking it) as they were, and change
    // nothing anyone shows.
    if previous.as_deref() == Some(digest.as_slice()) {
        return Ok(false);
    }
    tx.execute(
        "INSERT INTO refs(account,source,digest,metadata)
         VALUES(?1,?2,?3,?4)
         ON CONFLICT(account,source)
         DO UPDATE SET digest=excluded.digest,metadata=excluded.metadata",
        params![account, source_bytes, digest.as_slice(), metadata],
    )?;
    Ok(true)
}

impl MediaStore {
    /// Runs a read-only SQLite query against `media_index` via the shared `ReadPool`, ensuring
    /// the database file and schema have been initialized at least once this launch. If the
    /// direct read hits a corrupt/missing SQLite file, triggers the writer's canonical recovery
    /// path and retries once.
    pub(super) async fn read_index<T, F>(&self, query: F) -> Result<T, MediaError>
    where
        T: Send + 'static,
        F: Fn(&Transaction<'_>) -> rusqlite::Result<T> + Send + Sync + 'static,
    {
        self.index_ready
            .get_or_try_init(|| async {
                self.writer.cache_write(|_| Ok::<_, MediaError>(())).await
            })
            .await?;
        let query = Arc::new(query);
        let first = Arc::clone(&query);
        match self
            .readers
            .query(self.index_path.clone(), move |tx| first(tx))
            .await
        {
            Ok(value) => Ok(value),
            Err(WorkerError::Sqlite { .. }) => {
                // Drop any cached read handles for this file, rebuild via the canonical
                // rebuildable writer, then retry the read once.
                self.readers.evict_path(&self.index_path);
                self.writer.cache_write(|_| Ok::<_, MediaError>(())).await?;
                self.readers
                    .query(self.index_path.clone(), move |tx| query(tx))
                    .await
                    .map_err(MediaError::from)
            }
            Err(error) => Err(MediaError::from(error)),
        }
    }

    /// An avatar changed (a person's, as the gateway said, or a webhook's this session set):
    /// the held one is let go, and whoever shows it reads it again. `avatar` is a
    /// [`MediaSource::UserAvatar`] or a [`MediaSource::WebhookAvatar`].
    pub(crate) async fn invalidate_avatar(
        &self,
        session: &Session,
        avatar: MediaSource,
    ) -> Result<(), MediaError> {
        let _gate = self.gate.write().await;
        self.refreshes.clear_absent(session.account(), &avatar);
        // A removal grants nothing, so a newer connection does not undo it.
        let removed = self.remove_reference(session, None, &avatar).await;
        // The event invalidates an in-flight profile even for a first avatar or if
        // removing the rebuildable reference fails. A successful deletion already rang.
        if !matches!(removed, Ok(true)) {
            ring(announcer(session, &avatar).as_ref());
        }
        removed.map(|_| ())
    }

    pub(crate) async fn opened(
        &self,
        account: AccountId,
        channel: crate::Uuid,
    ) -> Result<(), MediaError> {
        let account = account_key(account);
        self.writer
            .cache_write(move |tx| -> Result<(), MediaError> {
                tx.execute(
                    "INSERT INTO history_access(account,channel,opened_order)
                     VALUES(?1,?2,(SELECT coalesce(max(opened_order),0)+1
                     FROM history_access))
                     ON CONFLICT(account,channel)
                     DO UPDATE SET opened_order=excluded.opened_order",
                    params![account, channel.as_bytes()],
                )?;
                Ok(())
            })
            .await
    }

    pub(crate) async fn last_opened(
        &self,
        account: AccountId,
        channel: crate::Uuid,
    ) -> Result<i64, MediaError> {
        let account = account_key(account);
        self.read_index(move |tx| {
            Ok(tx
                .query_row(
                    "SELECT opened_order FROM history_access WHERE account=?1 AND channel=?2",
                    params![account, channel.as_bytes()],
                    |row| row.get(0),
                )
                .optional()?
                .unwrap_or(0))
        })
        .await
    }

    /// Removes `source`'s reference for this account, at `generation`. Call it under the media
    /// gate.
    pub(super) async fn revoke_current(
        &self,
        session: &Session,
        generation: crate::Generation,
        source: &MediaSource,
    ) -> Result<(), MediaError> {
        self.remove_reference(session, Some(generation), source)
            .await
            .map(|_| ())
    }

    /// Removes `source`'s reference for this account, fenced by `generation` when given; whoever
    /// shows it hears of it in the same write. Returns whether one was held.
    async fn remove_reference(
        &self,
        session: &Session,
        generation: Option<crate::Generation>,
        source: &MediaSource,
    ) -> Result<bool, MediaError> {
        self.flights
            .end(session.account(), |flying| flying == source);
        let account = account_key(session.account());
        let key = source_key(source)?;
        let owner = session.clone();
        let listeners = announcer(session, source);
        self.writer
            .cache_write(move |tx| {
                let remove = || -> Result<bool, MediaError> {
                    let removed = tx.execute(
                        "DELETE FROM refs WHERE account=?1 AND source=?2",
                        params![account, key],
                    )?;
                    if removed > 0 {
                        ring(listeners.as_ref());
                    }
                    Ok(removed > 0)
                };
                match generation {
                    Some(generation) => owner.inner.epochs.apply(generation, remove)?,
                    None => remove(),
                }
            })
            .await
    }

    pub(super) async fn revoke_family(
        &self,
        session: &Session,
        generation: crate::Generation,
        source: &MediaSource,
    ) -> Result<(), MediaError> {
        let source = match source {
            MediaSource::Range { source, .. } => source.as_ref(),
            source => source,
        };
        let mut sources = vec![source.clone()];
        match source {
            MediaSource::Attachment(id) => sources.push(MediaSource::Thumbnail(*id)),
            MediaSource::Thumbnail(id) => sources.push(MediaSource::Attachment(*id)),
            _ => {}
        }
        self.flights.end(session.account(), |flying| {
            let whole = match flying {
                MediaSource::Range { source, .. } => source.as_ref(),
                flying => flying,
            };
            sources.contains(whole)
        });
        let account = account_key(session.account());
        for source in &sources {
            let listeners = announcer(session, source);
            let source = source_key(source)?;
            loop {
                let account = account.clone();
                let source = source.clone();
                let session = session.clone();
                let listeners = listeners.clone();
                let changed = self
                    .writer
                    .cache_write(move |tx| -> Result<_, MediaError> {
                        session
                            .inner
                            .epochs
                            .apply(generation, || -> Result<_, MediaError> {
                                let changed = tx.execute(
                                    "DELETE FROM refs WHERE rowid IN (
                                SELECT rowid FROM refs WHERE account=?1
                                AND (source=?2 OR
                                     json_extract(source,'$.Range.source')=CAST(?2 AS TEXT))
                                LIMIT 100)",
                                    params![account, source],
                                )?;
                                if changed > 0 {
                                    ring(listeners.as_ref());
                                }
                                Ok(changed)
                            })?
                    })
                    .await?;
                if changed == 0 {
                    break;
                }
            }
        }
        Ok(())
    }

    pub(super) async fn reference(
        &self,
        account: AccountId,
        source: &MediaSource,
    ) -> Result<Option<Reference>, MediaError> {
        if let MediaSource::OwnedGif(id) = source {
            return crate::expressions::owned::load_origin(&self.registry, account, *id)
                .await
                .map(|origin| {
                    origin.map(|origin| Reference {
                        digest: origin.digest,
                        content_type: Some("image/gif".into()),
                        range: None,
                    })
                })
                .map_err(|error| match error {
                    crate::OutgoingError::Storage(error) => error.into(),
                    crate::OutgoingError::Session(error) => error.into(),
                    _ => MediaError::InvalidData,
                });
        }
        let account = account_key(account);
        let source = source_key(source)?;
        let row: Option<(Vec<u8>, Vec<u8>)> = self
            .read_index(move |tx| {
                tx.query_row(
                    "SELECT digest,metadata
                     FROM refs
                     WHERE account=?1
                     AND source=?2",
                    params![account, source],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .optional()
            })
            .await?;
        row.map(|(digest, bytes)| {
            let reference: Reference =
                serde_json::from_slice(&bytes).map_err(|_| MediaError::InvalidData)?;
            if digest != reference.digest {
                return Err(MediaError::InvalidData);
            }
            Ok(reference)
        })
        .transpose()
    }

    /// Read-only batch lookup of held references for a set of serialized source keys, used so
    /// unchanged emoji pages skip disk writes and exclusive write-gate admission.
    pub(super) async fn references_for_sources(
        &self,
        account: AccountId,
        sources: Vec<Vec<u8>>,
    ) -> Result<HashMap<Vec<u8>, [u8; 32]>, MediaError> {
        if sources.is_empty() {
            return Ok(HashMap::new());
        }
        let account = account_key(account);
        let rows: Vec<(Vec<u8>, Vec<u8>)> = self
            .read_index(move |tx| {
                let mut stmt =
                    tx.prepare("SELECT digest FROM refs WHERE account=?1 AND source=?2")?;
                let mut found = Vec::with_capacity(sources.len());
                for source in &sources {
                    if let Some(digest) = stmt
                        .query_row(params![account, source], |row| row.get::<_, Vec<u8>>(0))
                        .optional()?
                    {
                        found.push((source.clone(), digest));
                    }
                }
                Ok(found)
            })
            .await?;
        let mut out = HashMap::with_capacity(rows.len());
        for (source, digest) in rows {
            if let Ok(digest) = <[u8; 32]>::try_from(digest) {
                out.insert(source, digest);
            }
        }
        Ok(out)
    }

    pub(super) async fn grant(
        &self,
        session: Session,
        generation: crate::Generation,
        source: MediaSource,
        reference: Reference,
    ) -> Result<(), MediaError> {
        self.grant_in(session, generation, source, reference, None)
            .await
    }

    /// Grants `reference` like [`Self::grant`], its file kept in the video space as
    /// `length_bytes` long. A file already held stays where it is held.
    pub(super) async fn grant_video(
        &self,
        session: Session,
        generation: crate::Generation,
        source: MediaSource,
        reference: Reference,
        length_bytes: u64,
    ) -> Result<(), MediaError> {
        let length_bytes = i64::try_from(length_bytes).map_err(|_| MediaError::TooLarge)?;
        self.grant_in(session, generation, source, reference, Some(length_bytes))
            .await
    }

    async fn grant_in(
        &self,
        session: Session,
        generation: crate::Generation,
        source: MediaSource,
        reference: Reference,
        video_bytes: Option<i64>,
    ) -> Result<(), MediaError> {
        let account_id = session.account();
        let account = account_key(account_id);
        let listeners = announcer(&session, &source);
        let source_bytes = source_key(&source)?;
        let metadata = serde_json::to_vec(&reference).map_err(|_| MediaError::InvalidData)?;
        let _flush = self.flush_lock.lock().await;
        let pending_touches = self.drain_pending_touches();
        let touch_digests: Vec<[u8; 32]> = pending_touches.iter().map(|(d, _)| *d).collect();
        let result = self
            .writer
            .cache_write(move |tx| {
                session
                    .inner
                    .epochs
                    .apply(generation, || -> Result<(), MediaError> {
                        let mut order: i64 = tx.query_row(
                            "SELECT coalesce(max(last_used),0) FROM files",
                            [],
                            |row| row.get(0),
                        )?;
                        if !touch_digests.is_empty() {
                            let mut stmt = tx.prepare(
                                "UPDATE files SET last_used=MAX(last_used,?1) WHERE digest=?2",
                            )?;
                            for digest in touch_digests {
                                order += 1;
                                stmt.execute(params![order, digest.as_slice()])?;
                            }
                        }
                        order += 1;
                        let changed = upsert_file_and_ref(
                            tx,
                            &account,
                            &source_bytes,
                            &reference.digest,
                            &metadata,
                            video_bytes,
                            order,
                        )?;
                        if changed {
                            ring(listeners.as_ref());
                        }
                        Ok(())
                    })?
            })
            .await;
        if result.is_err() && !pending_touches.is_empty() {
            self.remerge_pending_touches(pending_touches);
        }
        result?;
        self.refreshes.clear_absent(account_id, &source);
        Ok(())
    }

    /// Grants a batch of `(source, reference)` entries (such as an emoji page) in bounded SQLite
    /// transactions under the caller's media write gate.
    pub(super) async fn grant_batch(
        &self,
        session: Session,
        generation: crate::Generation,
        entries: Vec<(MediaSource, Reference)>,
    ) -> Result<(), MediaError> {
        if entries.is_empty() {
            return Ok(());
        }
        let account = account_key(session.account());
        let mut prepared = Vec::with_capacity(entries.len());
        for (source, reference) in entries {
            let source_bytes = source_key(&source)?;
            let metadata = serde_json::to_vec(&reference).map_err(|_| MediaError::InvalidData)?;
            prepared.push((source_bytes, reference.digest, metadata));
        }
        let flush = self.flush_lock.lock().await;
        if let Err(error) = self.flush_pending_locked(&flush).await {
            log::warn!("deferred media LRU flush before batch grant failed: {error}");
        }
        // Each entry updates up to 2 rows (files + refs); chunk at 200 to stay well under the
        // storage worker's 500-row transaction budget.
        for chunk in prepared.chunks(200) {
            let chunk: Vec<(Vec<u8>, [u8; 32], Vec<u8>)> = chunk.to_vec();
            let session = session.clone();
            let account = account.clone();
            self.writer
                .cache_write(move |tx| {
                    session
                        .inner
                        .epochs
                        .apply(generation, || -> Result<(), MediaError> {
                            let mut order: i64 = tx.query_row(
                                "SELECT coalesce(max(last_used),0) FROM files",
                                [],
                                |row| row.get(0),
                            )?;
                            for (source_bytes, digest, metadata) in chunk {
                                order += 1;
                                upsert_file_and_ref(
                                    tx,
                                    &account,
                                    &source_bytes,
                                    &digest,
                                    &metadata,
                                    None,
                                    order,
                                )?;
                            }
                            Ok(())
                        })?
                })
                .await?;
        }
        Ok(())
    }

    fn drain_pending_touches(&self) -> Vec<([u8; 32], u64)> {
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
        for (digest, seq) in failed {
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
    pub(super) fn note_access(&self, digest: [u8; 32]) {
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
        if wake_now {
            self.pending_notify.notify_one();
        }
        if spawn_task && let Ok(handle) = tokio::runtime::Handle::try_current() {
            let store = self.clone();
            handle.spawn(async move {
                let mut immediate = wake_now;
                loop {
                    if !immediate {
                        tokio::select! {
                            biased;
                            () = store.pending_notify.notified() => {}
                            () = tokio::time::sleep(PENDING_FLUSH_DELAY) => {}
                        }
                    }
                    if let Err(error) = store.flush_pending_updates().await {
                        log::warn!("deferred media LRU flush failed: {error}");
                    }
                    let next = {
                        let mut pending = store
                            .pending_updates
                            .lock()
                            .unwrap_or_else(PoisonError::into_inner);
                        if pending.touches.is_empty() {
                            pending.scheduled = false;
                            None
                        } else {
                            Some(pending.touches.len() >= PENDING_FLUSH_THRESHOLD)
                        }
                    };
                    match next {
                        Some(urgent) => immediate = urgent,
                        None => break,
                    }
                }
            });
        }
    }

    async fn flush_pending_locked(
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
                    order += 1;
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

    /// Marks `digest`'s file the most recently used, so eviction takes it last.
    pub(super) fn touch(&self, digest: [u8; 32]) {
        self.note_access(digest);
    }

    #[cfg(test)]
    pub(super) fn pending_touch_count(&self) -> usize {
        self.pending_updates
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .touches
            .len()
    }
}

/// Who hears that a picture reads differently, and which picture.
#[derive(Clone)]
struct Announcer {
    count: tokio::sync::watch::Sender<u64>,
    changed: tokio::sync::broadcast::Sender<MediaSource>,
    source: MediaSource,
}

/// Who hears that `source` reads differently: `session`'s changes, for a picture that changes
/// under one key ([`MediaSource::changes_in_place`]).
fn announcer(session: &Session, source: &MediaSource) -> Option<Announcer> {
    source.changes_in_place().then(|| Announcer {
        count: session.inner.media_changes.clone(),
        changed: session.inner.media_changed.clone(),
        source: source.clone(),
    })
}

/// Tells whoever listens; called inside the write that made the change, so no cancellation falls
/// between the two.
fn ring(listeners: Option<&Announcer>) {
    if let Some(listeners) = listeners {
        listeners
            .count
            .send_modify(|count| *count = count.wrapping_add(1));
        // No receiver is no one to tell.
        let _ = listeners.changed.send(listeners.source.clone());
    }
}
