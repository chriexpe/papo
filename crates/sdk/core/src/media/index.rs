//! Rebuildable reference grants and physical-file LRU; network authorization belongs to `MediaService`.

use super::{MediaError, MediaSource, MediaStore};
use crate::{AccountId, Session, storage_worker::WorkerError};
use rusqlite::{OptionalExtension, Transaction, params};
use serde::{Deserialize, Serialize};
use std::sync::Arc;

mod grants;
mod schema;
pub(super) use schema::initialize;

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
            Err(WorkerError::Sqlite { code }) => {
                // Reopen only for missing schema, unreadable or corrupt storage.
                // Transient contention only warrants a second read.
                if matches!(
                    code.map(|code| code & 0xff),
                    Some(
                        rusqlite::ffi::SQLITE_ERROR
                            | rusqlite::ffi::SQLITE_CANTOPEN
                            | rusqlite::ffi::SQLITE_CORRUPT
                            | rusqlite::ffi::SQLITE_NOTADB
                    )
                ) {
                    self.writer.reopen().await?;
                }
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
            grants::ring(grants::announcer(session, &avatar).as_ref());
        }
        removed.map(|_| ())
    }
    /// Opens may finish out of order. A single writer captures the previous launch's
    /// maximum once, then applies the caller's logical order, even on rapid reopen.
    pub(crate) async fn opened(
        &self,
        session: &Session,
        channel: crate::Uuid,
        order: u64,
    ) -> Result<(), MediaError> {
        let session = session.clone();
        let order = i64::try_from(order).map_err(|_| MediaError::InvalidData)?;
        self.writer
            .cache_write(move |tx| -> Result<(), MediaError> {
                // Removal deletes rows on this same writer after closing the session.
                // A delayed admission must never recreate them.
                if session.is_closed() {
                    return Ok(());
                }
                let base = &session.client.inner.history_access_base;
                if base.get().is_none() {
                    let highest = tx.query_row(
                        "SELECT coalesce(max(opened_order),0) FROM history_access",
                        [],
                        |row| row.get::<_, i64>(0),
                    )?;
                    let _ = base.set(highest);
                }
                let stamp = base
                    .get()
                    .and_then(|value| value.checked_add(order))
                    .ok_or(MediaError::InvalidData)?;
                tx.execute(
                    "INSERT INTO history_access(account,channel,opened_order)
                     VALUES(?1,?2,?3)
                     ON CONFLICT(account,channel)
                     DO UPDATE SET opened_order=excluded.opened_order
                     WHERE excluded.opened_order > history_access.opened_order",
                    params![account_key(session.account()), channel.as_bytes(), stamp],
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
        let listeners = grants::announcer(session, source);
        self.writer
            .cache_write(move |tx| {
                let remove = || -> Result<bool, MediaError> {
                    let removed = tx.execute(
                        "DELETE FROM refs WHERE account=?1 AND source=?2",
                        params![account, key],
                    )?;
                    if removed > 0 {
                        grants::ring(listeners.as_ref());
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
            _ => sources.extend(source.companion()),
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
            let listeners = grants::announcer(session, source);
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
                                    grants::ring(listeners.as_ref());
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
}
