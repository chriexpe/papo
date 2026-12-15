//! Bounded cache-hit admission and post-read authorization checks; hashing runs outside media exclusion.

use super::{MediaData, MediaError, MediaSource, MediaStore, index::Reference};
use crate::{Session, generation::Epoch};
use std::sync::Arc;

impl MediaStore {
    pub(super) async fn cached_reference(
        &self,
        session: &Session,
        epoch: &Epoch,
        source: &MediaSource,
        repair: bool,
    ) -> Result<Option<(Reference, MediaData)>, MediaError> {
        // Bound allocations before acquiring either exclusion or a file pin.
        let permit = Arc::clone(&self.reads)
            .acquire_owned()
            .await
            .map_err(|_| MediaError::TaskStopped)?;
        let (stored, version_before, pin) = {
            let _gate = self.gate.read().await;
            let version = self.ref_version();
            session.inner.epochs.validate(epoch.generation)?;
            let Some(stored) = self.reference_with_check(session.account(), source).await? else {
                return Ok(None);
            };
            let pin = self.pins.pin(stored.reference.digest);
            (stored, version, pin)
        };
        let reference = stored.reference;
        let result = self
            .read_reference(reference.clone(), stored.checked, pin, permit)
            .await;
        // Post-read authorization check under the shared read gate: re-queries SQLite only if a
        // reference mutation occurred during the read (or for OwnedGif, whose origin table is
        // updated independently of media `refs`).
        {
            let _gate = self.gate.read().await;
            session.inner.epochs.validate(epoch.generation)?;
            let mutated =
                self.ref_version() != version_before || matches!(source, MediaSource::OwnedGif(_));
            if mutated
                && self.reference(session.account(), source).await?.as_ref() != Some(&reference)
            {
                return Err(MediaError::Unavailable);
            }
            if let Ok((data, checked, _permit)) = result {
                self.note_access(reference.digest, checked);
                session.inner.epochs.validate(epoch.generation)?;
                return Ok(Some((reference, data)));
            }
        }
        // Repairable read failure: acquire exclusive write gate, re-check authorization, and revoke.
        let error = match result {
            Ok(_) => unreachable!(),
            Err(error) => error,
        };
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
