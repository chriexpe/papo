//! A finished stream's file: kept in the video space when it fits there, hashed and moved to its
//! content path under this account's reference. Fetching the bytes is `pump`'s; which files the
//! space keeps and trimming it, `videos`'.

use super::Download;
use crate::media::{
    MediaError,
    index::Reference,
    stream::{Instance, staging},
};
use std::sync::Arc;

impl Download {
    /// Every byte is in: kept when the file fits the video space, then hashed and moved to its
    /// content path under this account's reference, if the registration still stands. The
    /// reader reads on from the moved file, or from the partial one when it is not kept or the
    /// move fails.
    pub(super) async fn promote(&mut self) -> Result<(), MediaError> {
        let Some(path) = self
            .shared
            .lock()
            .partial
            .as_ref()
            .map(|partial| partial.path().to_owned())
        else {
            return Ok(());
        };
        let store = self.session.client.inner.media.clone();
        let length_bytes = match self.length_bytes {
            Some(length_bytes) => length_bytes,
            None => std::fs::metadata(&path)
                .map_err(|_| MediaError::Filesystem)?
                .len(),
        };
        // Decided before hashing: a file not kept is never read again.
        if !store.video_space.keeps(length_bytes) {
            // Not kept: waiters look again and fetch it themselves; the partial file goes
            // when the stream drops.
            drop(self.flight.take());
            return Ok(());
        }
        let digest = tokio::task::spawn_blocking(move || {
            // On disk before it is trusted: a later launch reads a kept file by its checked
            // instance without hashing it (`checks`), so its bytes must survive a power loss.
            std::fs::File::options()
                .write(true)
                .open(&path)
                .and_then(|file| file.sync_data())
                .map_err(|_| MediaError::Filesystem)?;
            staging::hash_file(&path)
        })
        .await
        .map_err(|_| MediaError::TaskStopped)??;
        let gate = Arc::clone(&store.gate).write_owned().await;
        let Some(flight) = self.flight.take() else {
            return Ok(());
        };
        if !flight.is_current() {
            // Invalidated meanwhile: the bytes stay out of the store, and go with the stream.
            return Ok(());
        }
        self.session.inner.epochs.validate(self.epoch.generation)?;
        let (root, pins, shared) = (
            store.root.clone(),
            store.pins.clone(),
            Arc::clone(&self.shared),
        );
        let target = tokio::task::spawn_blocking(move || {
            // Under the reader's lock, so a read finds the file where its path says. No collector
            // runs meanwhile: this holds the media gate.
            let mut state = shared.lock();
            let partial = state.partial.as_mut().ok_or(MediaError::Unavailable)?;
            let target = staging::promote(&root, partial, digest, &pins)?;
            state.path.clone_from(&target);
            state.pin = Some(pins.pin(digest));
            Ok::<_, MediaError>(target)
        })
        .await
        .map_err(|_| MediaError::TaskStopped)??;
        store.verified.record(digest, &target);
        let instance = Instance::of(&target);
        let reference = Reference {
            digest,
            content_type: self.content_type.clone(),
            range: None,
        };
        store
            .grant_video(
                self.session.clone(),
                self.epoch.generation,
                self.source.clone(),
                reference,
                length_bytes,
            )
            .await?;
        // A later launch reads it without hashing it again.
        if let Some(instance) = instance {
            store.keep_check(digest, instance).await;
        }
        // Its waiters look again, and find the file held.
        drop(flight);
        // Eviction takes the gate. This stream pins its own file, so only older videos make
        // room for it.
        drop(gate);
        // The file is stored either way: a failed trim is maintenance's to finish, not this
        // stream's failure.
        if let Err(error) = store.trim_videos().await {
            log::warn!("kept videos were not trimmed to their space: {error}");
        }
        Ok(())
    }
}
