//! Account-scoped grant admission and change publication. Callers hold the media gate.
use super::{Reference, account_key, source_key};
use crate::{
    AccountId, Session,
    media::{MediaError, MediaSource, MediaStore},
};
use rusqlite::{OptionalExtension, Transaction, params};
use std::collections::HashMap;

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
    let changed = tx.execute(
        "INSERT INTO refs(account,source,digest,metadata)
         VALUES(?1,?2,?3,?4)
         ON CONFLICT(account,source)
         DO UPDATE SET digest=excluded.digest,metadata=excluded.metadata
         WHERE refs.digest<>excluded.digest OR refs.metadata<>excluded.metadata",
        params![account, source_bytes, digest.as_slice(), metadata],
    )?;
    Ok(changed != 0)
}

impl MediaStore {
    /// Read-only batch lookup of held references for a set of serialized source keys, used so
    /// unchanged emoji pages skip disk writes. The caller holds the media gate.
    pub(in crate::media) async fn references_for_sources(
        &self,
        account: AccountId,
        sources: Vec<Vec<u8>>,
    ) -> Result<HashMap<Vec<u8>, Reference>, MediaError> {
        if sources.is_empty() {
            return Ok(HashMap::new());
        }
        let account = account_key(account);
        let rows = self
            .read_index(move |tx| {
                let mut stmt =
                    tx.prepare("SELECT digest,metadata FROM refs WHERE account=?1 AND source=?2")?;
                let mut found = Vec::with_capacity(sources.len());
                for source in &sources {
                    if let Some((digest, metadata)) = stmt
                        .query_row(params![account, source], |row| {
                            Ok((row.get::<_, Vec<u8>>(0)?, row.get::<_, Vec<u8>>(1)?))
                        })
                        .optional()?
                    {
                        found.push((source.clone(), digest, metadata));
                    }
                }
                Ok(found)
            })
            .await?;
        let mut out = HashMap::with_capacity(rows.len());
        for (source, digest, metadata) in rows {
            if let Ok(reference) = serde_json::from_slice::<Reference>(&metadata)
                && digest == reference.digest
            {
                out.insert(source, reference);
            }
        }
        Ok(out)
    }

    pub(in crate::media) async fn grant(
        &self,
        session: Session,
        generation: crate::Generation,
        source: MediaSource,
        reference: Reference,
    ) -> Result<(), MediaError> {
        self.grant_in(session, generation, vec![(source, reference)], None)
            .await
    }

    /// Grants `reference` like [`Self::grant`], its file kept in the video space as
    /// `length_bytes` long. A file already held stays where it is held.
    pub(in crate::media) async fn grant_video(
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
            vec![(source, reference)],
            Some(length_bytes),
        )
        .await
    }

    /// The caller publishes at most one emoji page under the same media gate.
    pub(in crate::media) async fn grant_batch(
        &self,
        session: Session,
        generation: crate::Generation,
        entries: Vec<(MediaSource, Reference)>,
    ) -> Result<(), MediaError> {
        self.grant_in(session, generation, entries, None).await
    }

    async fn grant_in(
        &self,
        session: Session,
        generation: crate::Generation,
        entries: Vec<(MediaSource, Reference)>,
        video_bytes: Option<i64>,
    ) -> Result<(), MediaError> {
        if entries.is_empty() {
            return Ok(());
        }
        if entries.len() > 25 {
            return Err(MediaError::InvalidData);
        }
        let account_id = session.account();
        let account = account_key(account_id);
        let mut prepared = Vec::with_capacity(entries.len());
        for (source, reference) in &entries {
            let key = source_key(source)?;
            let metadata = serde_json::to_vec(reference).map_err(|_| MediaError::InvalidData)?;
            prepared.push((key, reference.digest, metadata, announcer(&session, source)));
        }

        let flush = self.flush_lock.lock().await;
        if let Err(error) = self.flush_pending_locked(&flush).await {
            // An old failed touch must neither block this grant nor replay after it.
            // The write gate excludes new cache hits while the batch is discarded.
            self.drain_pending_touches();
            log::warn!("discarding failed media LRU batch before grant: {error}");
        }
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
                        for (key, digest, metadata, listeners) in prepared {
                            order = order.saturating_add(1);
                            if upsert_file_and_ref(
                                tx,
                                &account,
                                &key,
                                &digest,
                                &metadata,
                                video_bytes,
                                order,
                            )? {
                                ring(listeners.as_ref());
                            }
                        }
                        Ok(())
                    })?
            })
            .await?;
        for (source, _) in entries {
            self.refreshes.clear_absent(account_id, &source);
        }
        Ok(())
    }
}

/// Who hears that a picture reads differently, and which picture.
#[derive(Clone)]
pub(super) struct Announcer {
    count: tokio::sync::watch::Sender<u64>,
    changed: tokio::sync::broadcast::Sender<MediaSource>,
    source: MediaSource,
}

/// Who hears that `source` reads differently: `session`'s changes, for a picture that changes
/// under one key ([`MediaSource::changes_in_place`]).
pub(super) fn announcer(session: &Session, source: &MediaSource) -> Option<Announcer> {
    source.changes_in_place().then(|| Announcer {
        count: session.inner.media_changes.clone(),
        changed: session.inner.media_changed.clone(),
        source: source.clone(),
    })
}

/// Tells whoever listens; called inside the write that made the change, so no cancellation falls
/// between the two.
pub(super) fn ring(listeners: Option<&Announcer>) {
    if let Some(listeners) = listeners {
        listeners
            .count
            .send_modify(|count| *count = count.wrapping_add(1));
        // No receiver is no one to tell.
        let _ = listeners.changed.send(listeners.source.clone());
    }
}
