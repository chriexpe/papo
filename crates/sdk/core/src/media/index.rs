//! Rebuildable reference grants and physical-file LRU; network authorization belongs to `MediaService`.

use super::{MediaError, MediaSource, MediaStore, stream::Instance};
use crate::{AccountId, Session};
use rusqlite::{OptionalExtension, Transaction, params};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    sync::{PoisonError, atomic::Ordering},
    time::Duration,
};

mod schema;
pub(super) use schema::initialize;

/// Threshold at which coalesced LRU touches / check updates trigger an async batch flush.
const PENDING_FLUSH_THRESHOLD: usize = 32;
/// Debounce window for coalescing cache-hit LRU metadata writes into one SQLite transaction.
const PENDING_FLUSH_DELAY: Duration = Duration::from_millis(500);

/// Coalesced `last_used` touches and verified-file instance checks waiting for one batch write.
#[derive(Default)]
pub(super) struct PendingUpdates {
    /// Ordered digest touches (oldest -> newest) so LRU ordering stays exact when flushed.
    touches: Vec<[u8; 32]>,
    /// Verified file instances to persist into `files(checked_bytes, checked_modified_ns)`.
    checks: HashMap<[u8; 32], (i64, i64)>,
    /// Whether a debounced flush task is currently scheduled.
    scheduled: bool,
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
pub(super) struct Reference {
    pub digest: [u8; 32],
    pub content_type: Option<String>,
    #[serde(default)]
    pub range: Option<super::MediaRange>,
}

/// Reference plus the last verified file instance read in one single `ReadPool` query.
pub(super) struct StoredReference {
    pub reference: Reference,
    pub checked: Option<Instance>,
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

impl MediaStore {
    /// Runs a read-only SQLite query against `media_index` via the shared `ReadPool`, ensuring
    /// the database file and schema have been initialized at least once this launch.
    pub(super) async fn read_index<T, F>(&self, query: F) -> Result<T, MediaError>
    where
        T: Send + 'static,
        F: FnOnce(&Transaction<'_>) -> rusqlite::Result<T> + Send + 'static,
    {
        self.index_ready
            .get_or_try_init(|| async {
                self.writer.cache_write(|_| Ok::<_, MediaError>(())).await
            })
            .await?;
        self.readers
            .query(self.index_path.clone(), query)
            .await
            .map_err(MediaError::from)
    }

    pub(super) fn bump_ref_version(&self) {
        self.ref_version.fetch_add(1, Ordering::AcqRel);
    }

    pub(super) fn ref_version(&self) -> u64 {
        self.ref_version.load(Ordering::Acquire)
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
        let removed = self
            .writer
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
            .await?;
        if removed {
            self.bump_ref_version();
        }
        Ok(removed)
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
                if changed > 0 {
                    self.bump_ref_version();
                }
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
        self.reference_with_check(account, source)
            .await
            .map(|stored| stored.map(|entry| entry.reference))
    }

    pub(super) async fn reference_with_check(
        &self,
        account: AccountId,
        source: &MediaSource,
    ) -> Result<Option<StoredReference>, MediaError> {
        if let MediaSource::OwnedGif(id) = source {
            return crate::expressions::owned::load_origin(&self.registry, account, *id)
                .await
                .map(|origin| {
                    origin.map(|origin| StoredReference {
                        reference: Reference {
                            digest: origin.digest,
                            content_type: Some("image/gif".into()),
                            range: None,
                        },
                        checked: None,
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
        let row: Option<(Vec<u8>, Vec<u8>, Option<i64>, Option<i64>)> = self
            .read_index(move |tx| {
                tx.query_row(
                    "SELECT refs.digest,metadata,files.checked_bytes,files.checked_modified_ns
                     FROM refs
                     JOIN files ON files.digest=refs.digest
                     WHERE account=?1
                     AND source=?2",
                    params![account, source],
                    |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?)),
                )
                .optional()
            })
            .await?;
        row.map(|(digest, bytes, checked_bytes, checked_modified_ns)| {
            let reference: Reference =
                serde_json::from_slice(&bytes).map_err(|_| MediaError::InvalidData)?;
            if digest != reference.digest {
                return Err(MediaError::InvalidData);
            }
            let checked = match (checked_bytes, checked_modified_ns) {
                (Some(length), Some(modified_ns)) => Instance::from_stored(length, modified_ns),
                _ => None,
            };
            Ok(StoredReference { reference, checked })
        })
        .transpose()
    }

    #[cfg(test)]
    pub(super) async fn grant(
        &self,
        session: Session,
        generation: crate::Generation,
        source: MediaSource,
        reference: Reference,
    ) -> Result<(), MediaError> {
        self.grant_in(session, generation, source, reference, None, None)
            .await
    }

    pub(super) async fn grant_checked(
        &self,
        session: Session,
        generation: crate::Generation,
        source: MediaSource,
        reference: Reference,
        checked: Option<Instance>,
    ) -> Result<(), MediaError> {
        self.grant_in(session, generation, source, reference, None, checked)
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
        self.grant_in(
            session,
            generation,
            source,
            reference,
            Some(length_bytes),
            None,
        )
        .await
    }

    async fn grant_in(
        &self,
        session: Session,
        generation: crate::Generation,
        source: MediaSource,
        reference: Reference,
        video_bytes: Option<i64>,
        checked: Option<Instance>,
    ) -> Result<(), MediaError> {
        let account_id = session.account();
        let account = account_key(account_id);
        let listeners = announcer(&session, &source);
        let source_bytes = source_key(&source)?;
        let metadata = serde_json::to_vec(&reference).map_err(|_| MediaError::InvalidData)?;
        let (checked_bytes, checked_modified_ns) = checked
            .and_then(Instance::stored)
            .map_or((None, None), |(b, m)| (Some(b), Some(m)));
        let changed = self
            .writer
            .cache_write(move |tx| {
                session
                    .inner
                    .epochs
                    .apply(generation, || -> Result<bool, MediaError> {
                        let order: i64 = tx.query_row(
                            "SELECT coalesce(max(last_used),0)+1 FROM files",
                            [],
                            |row| row.get(0),
                        )?;
                        tx.execute(
                            "INSERT INTO files(digest,last_used,video_bytes,checked_bytes,checked_modified_ns)
                             VALUES(?1,?2,?3,?4,?5)
                             ON CONFLICT(digest)
                             DO UPDATE SET last_used=excluded.last_used,
                                           checked_bytes=coalesce(excluded.checked_bytes,files.checked_bytes),
                                           checked_modified_ns=coalesce(excluded.checked_modified_ns,files.checked_modified_ns)",
                            params![
                                reference.digest.as_slice(),
                                order,
                                video_bytes,
                                checked_bytes,
                                checked_modified_ns
                            ],
                        )?;
                        let previous: Option<Vec<u8>> = tx
                            .query_row(
                                "SELECT digest FROM refs WHERE account=?1 AND source=?2",
                                params![account, source_bytes],
                                |row| row.get(0),
                            )
                            .optional()?;
                        // The same bytes again leave the reference (and a read checking it) as
                        // they were, and change nothing anyone shows.
                        if previous.as_deref() == Some(reference.digest.as_slice()) {
                            return Ok(false);
                        }
                        tx.execute(
                            "INSERT INTO refs(account,source,digest,metadata)
                             VALUES(?1,?2,?3,?4)
                             ON CONFLICT(account,source)
                             DO UPDATE SET digest=excluded.digest,metadata=excluded.metadata",
                            params![account, source_bytes, reference.digest.as_slice(), metadata],
                        )?;
                        ring(listeners.as_ref());
                        Ok(true)
                    })?
            })
            .await?;
        self.refreshes.clear_absent(account_id, &source);
        if changed {
            self.bump_ref_version();
        }
        Ok(())
    }

    /// Grants a batch of `(source, reference, checked)` entries (such as an emoji page) in one
    /// SQLite transaction under the caller's media write gate.
    pub(super) async fn grant_batch(
        &self,
        session: Session,
        generation: crate::Generation,
        entries: Vec<(MediaSource, Reference, Option<Instance>)>,
    ) -> Result<(), MediaError> {
        if entries.is_empty() {
            return Ok(());
        }
        let account = account_key(session.account());
        let mut prepared = Vec::with_capacity(entries.len());
        for (source, reference, checked) in entries {
            let source_bytes = source_key(&source)?;
            let metadata = serde_json::to_vec(&reference).map_err(|_| MediaError::InvalidData)?;
            let (checked_bytes, checked_modified_ns) = checked
                .and_then(Instance::stored)
                .map_or((None, None), |(b, m)| (Some(b), Some(m)));
            prepared.push((
                source_bytes,
                reference.digest,
                metadata,
                checked_bytes,
                checked_modified_ns,
            ));
        }
        let any_changed = self
            .writer
            .cache_write(move |tx| {
                session
                    .inner
                    .epochs
                    .apply(generation, || -> Result<bool, MediaError> {
                        let mut order: i64 = tx.query_row(
                            "SELECT coalesce(max(last_used),0) FROM files",
                            [],
                            |row| row.get(0),
                        )?;
                        let mut any_changed = false;
                        let mut upsert_file = tx.prepare(
                            "INSERT INTO files(digest,last_used,video_bytes,checked_bytes,checked_modified_ns)
                             VALUES(?1,?2,NULL,?3,?4)
                             ON CONFLICT(digest)
                             DO UPDATE SET last_used=excluded.last_used,
                                           checked_bytes=coalesce(excluded.checked_bytes,files.checked_bytes),
                                           checked_modified_ns=coalesce(excluded.checked_modified_ns,files.checked_modified_ns)",
                        )?;
                        let mut select_ref = tx.prepare(
                            "SELECT digest FROM refs WHERE account=?1 AND source=?2",
                        )?;
                        let mut upsert_ref = tx.prepare(
                            "INSERT INTO refs(account,source,digest,metadata)
                             VALUES(?1,?2,?3,?4)
                             ON CONFLICT(account,source)
                             DO UPDATE SET digest=excluded.digest,metadata=excluded.metadata",
                        )?;
                        for (source_bytes, digest, metadata, checked_bytes, checked_modified_ns) in
                            prepared
                        {
                            order += 1;
                            upsert_file.execute(params![
                                digest.as_slice(),
                                order,
                                checked_bytes,
                                checked_modified_ns
                            ])?;
                            let previous: Option<Vec<u8>> = select_ref
                                .query_row(params![account, source_bytes], |row| row.get(0))
                                .optional()?;
                            if previous.as_deref() == Some(digest.as_slice()) {
                                continue;
                            }
                            upsert_ref.execute(params![
                                account,
                                source_bytes,
                                digest.as_slice(),
                                metadata
                            ])?;
                            any_changed = true;
                        }
                        Ok(any_changed)
                    })?
            })
            .await?;
        if any_changed {
            self.bump_ref_version();
        }
        Ok(())
    }

    /// Records a cache-hit LRU touch (and optional verified file instance) for coalesced batch
    /// persistence, scheduling a single debounced background flush instead of blocking every read
    /// on a synchronous SQLite write transaction.
    pub(super) fn note_access(&self, digest: [u8; 32], checked: Option<Instance>) {
        let should_spawn = {
            let mut pending = self
                .pending_updates
                .lock()
                .unwrap_or_else(PoisonError::into_inner);
            pending.touches.push(digest);
            if let Some((length, modified_ns)) = checked.and_then(Instance::stored) {
                pending.checks.insert(digest, (length, modified_ns));
            }
            let urgent = pending.touches.len() >= PENDING_FLUSH_THRESHOLD;
            if pending.scheduled {
                None
            } else {
                pending.scheduled = true;
                Some(urgent)
            }
        };
        if let Some(urgent) = should_spawn {
            let store = self.clone();
            if let Ok(handle) = tokio::runtime::Handle::try_current() {
                handle.spawn(async move {
                    if !urgent {
                        tokio::time::sleep(PENDING_FLUSH_DELAY).await;
                    }
                    let _ = store.flush_pending_updates().await;
                });
            }
        }
    }

    /// Flushes all coalesced `last_used` touches and verified-file instance checks in one SQLite
    /// transaction. Called automatically before eviction so LRU ordering is exact.
    pub(super) async fn flush_pending_updates(&self) -> Result<(), MediaError> {
        let (touches, checks) = {
            let mut pending = self
                .pending_updates
                .lock()
                .unwrap_or_else(PoisonError::into_inner);
            pending.scheduled = false;
            if pending.touches.is_empty() && pending.checks.is_empty() {
                return Ok(());
            }
            let touches = std::mem::take(&mut pending.touches);
            let checks = std::mem::take(&mut pending.checks);
            (touches, checks)
        };
        // Keep only the last occurrence of each digest so recency order is preserved with minimal
        // SQLite statements.
        let mut seen = std::collections::HashSet::with_capacity(touches.len());
        let mut ordered = Vec::with_capacity(touches.len());
        for digest in touches.into_iter().rev() {
            if seen.insert(digest) {
                ordered.push(digest);
            }
        }
        ordered.reverse();
        self.writer
            .cache_write(move |tx| -> Result<(), MediaError> {
                if !ordered.is_empty() {
                    let mut order: i64 =
                        tx.query_row("SELECT coalesce(max(last_used),0) FROM files", [], |row| {
                            row.get(0)
                        })?;
                    let mut stmt = tx.prepare("UPDATE files SET last_used=?1 WHERE digest=?2")?;
                    for digest in ordered {
                        order += 1;
                        stmt.execute(params![order, digest.as_slice()])?;
                    }
                }
                if !checks.is_empty() {
                    let mut stmt = tx.prepare(
                        "UPDATE files SET checked_bytes=?2,checked_modified_ns=?3 WHERE digest=?1",
                    )?;
                    for (digest, (length_bytes, modified_ns)) in checks {
                        stmt.execute(params![digest.as_slice(), length_bytes, modified_ns])?;
                    }
                }
                Ok(())
            })
            .await
    }

    /// Marks `digest`'s file the most recently used, so eviction takes it last.
    pub(super) async fn touch(&self, digest: [u8; 32]) -> Result<(), MediaError> {
        self.note_access(digest, None);
        Ok(())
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
