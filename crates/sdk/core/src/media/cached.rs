//! Reading a previously authorized representation under the media gate, and revoking a broken
//! one when the caller asks to repair it.

use super::{MediaData, MediaError, MediaSource, MediaStore, index::Reference};
use crate::{Session, generation::Epoch};
use std::sync::Arc;

impl MediaStore {
    /// Reads `source` for `session` if it currently holds a reference.
    ///
    /// Uses a shared read lock on `gate` and the bounded `ReadPool` so concurrent cache hits run
    /// in parallel, while always re-verifying the reference and epoch after the asynchronous file
    /// read completes. When `repair` is true and the file is damaged or gone, acquires the
    /// exclusive write lock, re-checks authorization, revokes the broken reference, and returns
    /// `Ok(None)` so a download can replace it.
    pub(super) async fn cached_reference(
        &self,
        session: &Session,
        epoch: &Epoch,
        source: &MediaSource,
        repair: bool,
    ) -> Result<Option<(Reference, MediaData)>, MediaError> {
        // Gallery IDs can be revoked independently. The relay specifies no-store.
        if matches!(source, MediaSource::EmbedPicture { .. }) {
            return Ok(None);
        }
        let read_pool = if source.is_small_visual() {
            &self.small_reads
        } else {
            &self.reads
        };
        let permit = Arc::clone(read_pool)
            .acquire_owned()
            .await
            .map_err(|_| MediaError::TaskStopped)?;
        let (reference, pin) = {
            let _gate = self.gate.read().await;
            session.inner.epochs.validate(epoch.generation)?;
            let Some(reference) = self.reference(session.account(), source).await? else {
                return Ok(None);
            };
            let pin = self.pins.pin(reference.digest);
            (reference, pin)
        };
        let result = self
            .read_reference(reference.clone(), source.is_small_visual(), pin, permit)
            .await;
        // Always re-verify authorization and reference identity after the asynchronous read under
        // the shared read lock.
        {
            let _gate = self.gate.read().await;
            session.inner.epochs.validate(epoch.generation)?;
            if self.reference(session.account(), source).await?.as_ref() != Some(&reference) {
                return Err(MediaError::Unavailable);
            }
            if let Ok((data, _permit)) = result {
                self.touch(reference.digest);
                session.inner.epochs.validate(epoch.generation)?;
                return Ok(Some((reference, data)));
            }
        }
        // Repairable read failure: acquire exclusive write gate, re-check authorization, and revoke.
        let Err(error) = result else { unreachable!() };
        if !repair {
            return Err(error);
        }
        let _gate = self.gate.write().await;
        session.inner.epochs.validate(epoch.generation)?;
        if self.reference(session.account(), source).await?.as_ref() != Some(&reference) {
            return Err(MediaError::Unavailable);
        }
        match error {
            // Too large to read whole is not damaged for a kept video, which plays by ranges;
            // any other file was written within that size, so past it, it is.
            MediaError::TooLarge if self.is_kept_video(reference.digest).await? => {
                Err(MediaError::TooLarge)
            }
            MediaError::Unavailable | MediaError::InvalidData | MediaError::TooLarge => {
                self.revoke_current(session, epoch.generation, source)
                    .await?;
                Ok(None)
            }
            error => Err(error),
        }
    }
}

#[cfg(test)]
mod tests {
    //! Queued reads do not pin content. A legacy grant cannot expand the small-visual budget.
    use super::*;
    use crate::Uuid;
    use crate::media::{
        Space,
        race_tests::{client, grant, session},
    };

    #[test]
    fn blocked_small_read_does_not_pin_and_cannot_use_an_evicted_grant() {
        let directory = tempfile::tempdir().unwrap();
        let mut client = client(&directory);
        client
            .block_on(async {
                let owner = session(&client, 1).await;
                let store = &owner.client.inner.media;
                let source = MediaSource::Thumbnail(Uuid::from_u128(4));
                let digest = grant(&owner, source.clone(), &[1; 32]).await;
                let permits = store.small_reads.acquire_many(4).await.unwrap();
                let epoch = owner.inner.epochs.current();
                let mut read =
                    std::pin::pin!(store.cached_reference(&owner, &epoch, &source, false));
                assert!(futures_util::poll!(&mut read).is_pending());
                assert!(!store.pins.contains(&digest));
                assert!(store.evict_one(Space::Ordinary).await.unwrap().is_some());
                drop(permits);
                assert!(read.await.unwrap().is_none());
            })
            .unwrap();
        client.shutdown().unwrap();
    }

    #[test]
    fn oversized_preexisting_avatar_is_rejected_and_repair_retires_only_its_grant() {
        let directory = tempfile::tempdir().unwrap();
        let mut client = client(&directory);
        client
            .block_on(async {
                let owner = session(&client, 1).await;
                let store = &owner.client.inner.media;
                let source = MediaSource::UserAvatar {
                    user: Uuid::from_u128(5),
                };
                let full = MediaSource::Attachment(Uuid::from_u128(6));
                let bytes = vec![9; papo_api::media::SMALL_VISUAL_LIMIT_BYTES + 1];
                grant(&owner, source.clone(), &bytes).await;
                grant(&owner, full.clone(), &bytes).await;
                let epoch = owner.inner.epochs.current();
                assert!(matches!(
                    store.cached_reference(&owner, &epoch, &source, false).await,
                    Err(MediaError::TooLarge)
                ));
                assert!(
                    store
                        .cached_reference(&owner, &epoch, &source, true)
                        .await
                        .unwrap()
                        .is_none()
                );
                assert!(
                    store
                        .reference(owner.account(), &source)
                        .await
                        .unwrap()
                        .is_none()
                );
                assert_eq!(
                    owner
                        .media()
                        .cached(full)
                        .await
                        .unwrap()
                        .value
                        .bytes
                        .as_ref(),
                    bytes
                );
            })
            .unwrap();
        client.shutdown().unwrap();
    }
}
