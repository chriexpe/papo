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
        let (reference, pin) = {
            let _gate = self.gate.read().await;
            session.inner.epochs.validate(epoch.generation)?;
            let Some(reference) = self.reference(session.account(), source).await? else {
                return Ok(None);
            };
            let pin = self.pins.pin(reference.digest);
            (reference, pin)
        };
        let read_pool = if source.is_small_visual() {
            &self.small_reads
        } else {
            &self.reads
        };
        let permit = Arc::clone(read_pool)
            .acquire_owned()
            .await
            .map_err(|_| MediaError::TaskStopped)?;
        let result = self.read_reference(reference.clone(), pin, permit).await;
        // Always re-verify authorization and reference identity after the asynchronous read under
        // the shared read lock.
        {
            let _gate = self.gate.read().await;
            session.inner.epochs.validate(epoch.generation)?;
            if self.reference(session.account(), source).await?.as_ref() != Some(&reference) {
                return Err(MediaError::Unavailable);
            }
            if let Ok((data, _permit)) = result {
                self.note_access(reference.digest);
                session.inner.epochs.validate(epoch.generation)?;
                return Ok(Some((reference, data)));
            }
        }
        // Repairable read failure: acquire exclusive write gate, re-check authorization, and revoke.
        let Err(error) = result else { unreachable!() };
        let _gate = self.gate.write().await;
        session.inner.epochs.validate(epoch.generation)?;
        if self.reference(session.account(), source).await?.as_ref() != Some(&reference) {
            return Err(MediaError::Unavailable);
        }
        match error {
            // Too large to read whole is not damaged for a kept video, which plays by ranges;
            // any other file was written within that size, so past it, it is.
            MediaError::TooLarge if repair && self.is_kept_video(reference.digest).await? => {
                Err(MediaError::TooLarge)
            }
            MediaError::Unavailable | MediaError::InvalidData | MediaError::TooLarge if repair => {
                self.revoke_current(session, epoch.generation, source)
                    .await?;
                Ok(None)
            }
            error => Err(error),
        }
    }
}
