//! Rebuildable reference grants and physical-file LRU; network authorization belongs to `MediaService`.

use super::{MediaError, MediaSource, MediaStore};
use crate::{AccountId, Session};
use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};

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
    /// An avatar changed (a person's, as the gateway said, or a webhook's this session set):
    /// the held one is let go, and whoever shows it reads it again. `avatar` is a
    /// [`MediaSource::UserAvatar`] or a [`MediaSource::WebhookAvatar`].
    pub(crate) async fn invalidate_avatar(
        &self,
        session: &Session,
        avatar: MediaSource,
    ) -> Result<(), MediaError> {
        let _gate = self.gate.lock().await;
        // A removal grants nothing, so a newer connection does not undo it.
        let removed = self.remove_reference(session, None, &avatar).await;
        // The event invalidates an in-flight profile even for a first avatar or if
        // removing the rebuildable reference fails. A successful deletion already rang.
        if !matches!(removed, Ok(true)) {
            ring(announcer(session, &avatar).as_ref());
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
        self.writer
            .cache_write(move |tx| -> Result<i64, MediaError> {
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
        self.writer
            .cache_write(move |tx| {
                let bytes: Option<(Vec<u8>, Vec<u8>)> = tx
                    .query_row(
                        "SELECT refs.digest,metadata
                     FROM refs
                     JOIN files ON files.digest=refs.digest
                     WHERE account=?1
                     AND source=?2",
                        params![account, source],
                        |row| Ok((row.get(0)?, row.get(1)?)),
                    )
                    .optional()?;
                bytes
                    .map(|(digest, bytes)| {
                        let reference: Reference =
                            serde_json::from_slice(&bytes).map_err(|_| MediaError::InvalidData)?;
                        if digest != reference.digest {
                            return Err(MediaError::InvalidData);
                        }
                        Ok(reference)
                    })
                    .transpose()
            })
            .await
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
        let account = account_key(session.account());
        let listeners = announcer(&session, &source);
        let source = source_key(&source)?;
        let metadata = serde_json::to_vec(&reference).map_err(|_| MediaError::InvalidData)?;
        self.writer
            .cache_write(move |tx| {
                session
                    .inner
                    .epochs
                    .apply(generation, || -> Result<(), MediaError> {
                        let order: i64 = tx.query_row(
                            "SELECT coalesce(max(last_used),0)+1 FROM files",
                            [],
                            |row| row.get(0),
                        )?;
                        tx.execute(
                            "INSERT INTO files(digest,last_used,video_bytes)
                     VALUES(?1,?2,?3)
                     ON CONFLICT(digest)
                     DO UPDATE SET last_used=excluded.last_used",
                            params![reference.digest.as_slice(), order, video_bytes],
                        )?;
                        let previous: Option<Vec<u8>> = tx
                            .query_row(
                                "SELECT digest FROM refs WHERE account=?1 AND source=?2",
                                params![account, source],
                                |row| row.get(0),
                            )
                            .optional()?;
                        // The same bytes again leave the reference (and a read checking it) as
                        // they were, and change nothing anyone shows.
                        if previous.as_deref() == Some(reference.digest.as_slice()) {
                            return Ok(());
                        }
                        tx.execute(
                            "INSERT INTO refs(account,source,digest,metadata)
                     VALUES(?1,?2,?3,?4)
                     ON CONFLICT(account,source)
                     DO UPDATE SET digest=excluded.digest,metadata=excluded.metadata",
                            params![account, source, reference.digest.as_slice(), metadata],
                        )?;
                        ring(listeners.as_ref());
                        Ok(())
                    })?
            })
            .await
    }

    /// Marks `digest`'s file the most recently used, so eviction takes it last.
    pub(super) async fn touch(&self, digest: [u8; 32]) -> Result<(), MediaError> {
        self.writer
            .cache_write(move |tx| {
                tx.execute(
                    "UPDATE files SET last_used=(SELECT coalesce(max(last_used),0)+1
                     FROM files)
                     WHERE digest=?1",
                    [digest.as_slice()],
                )?;
                Ok(())
            })
            .await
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
