//! The video space: where a stream's file is kept once every byte is in, apart from the
//! ordinary cache, so watching a video never pushes pictures out. Owns its size (which a client
//! changes at runtime), whether a finished stream is kept, and trimming kept files to the size.
//! Physical measurement is `disk_budget`'s; eviction itself is `eviction`'s.
//!
//! A stream whose file is larger than the space, or any stream while the space is off (zero),
//! still plays: its partial file is read in place and removed when the stream drops.

use super::{MediaError, MediaStore};
use rusqlite::OptionalExtension;
use std::{
    collections::HashMap,
    sync::{
        Arc,
        atomic::{AtomicU64, Ordering},
    },
};

/// Which store a file is evicted from.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Space {
    /// The ordinary cache: pictures, whole downloads and everything not streamed.
    Ordinary,
    /// Files kept from finished streams.
    Video,
}

/// The video space's size in bytes, shared by the store and the client; zero turns it off.
#[derive(Clone, Debug, Default)]
pub(crate) struct VideoSpace {
    bytes: Arc<AtomicU64>,
    /// One trim at a time, so two never evict for the same excess.
    trimming: Arc<tokio::sync::Mutex<()>>,
}

impl VideoSpace {
    pub(crate) fn bytes(&self) -> u64 {
        self.bytes.load(Ordering::Relaxed)
    }

    pub(crate) fn set(&self, bytes: u64) {
        self.bytes.store(bytes, Ordering::Relaxed);
    }

    /// Whether a finished stream of `length_bytes` is kept: only one that fits the space alone.
    pub(crate) fn keeps(&self, length_bytes: u64) -> bool {
        let space_bytes = self.bytes();
        space_bytes > 0 && length_bytes <= space_bytes
    }
}

impl MediaStore {
    /// Evicts kept videos, least recently used first, until what is kept fits the space. A file
    /// a reader pins stays, so a video being watched can leave the space over for a while.
    /// Returns how many files were evicted.
    /// # Errors
    /// Returns index, filesystem or task failures.
    pub(crate) async fn trim_videos(&self) -> Result<u64, MediaError> {
        let _trimming = self.video_space.trimming.lock().await;
        let mut evicted = 0;
        while self.kept_video_bytes().await? > self.video_space.bytes() {
            if self.evict_one(Space::Video).await?.is_none() {
                break;
            }
            evicted += 1;
        }
        Ok(evicted)
    }

    /// Every file the index holds and the space it is in, for measurement: a content file it
    /// doesn't name is an orphan.
    /// # Errors
    /// Returns index failures, or invalid data for a malformed digest.
    pub(crate) async fn indexed_files(&self) -> Result<HashMap<[u8; 32], Space>, MediaError> {
        let rows: Vec<(Vec<u8>, bool)> = self
            .writer
            .cache_write(|tx| -> Result<_, MediaError> {
                Ok(tx
                    .prepare("SELECT digest,video_bytes IS NOT NULL FROM files")?
                    .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?
                    .collect::<Result<_, _>>()?)
            })
            .await?;
        rows.into_iter()
            .map(|(digest, video)| {
                let digest = digest.try_into().map_err(|_| MediaError::InvalidData)?;
                Ok((digest, if video { Space::Video } else { Space::Ordinary }))
            })
            .collect()
    }

    /// Whether `digest`'s file is kept in the video space.
    /// # Errors
    /// Returns index failures.
    pub(crate) async fn is_kept_video(&self, digest: [u8; 32]) -> Result<bool, MediaError> {
        self.writer
            .cache_write(move |tx| -> Result<_, MediaError> {
                Ok(tx
                    .query_row(
                        "SELECT 1 FROM files WHERE digest=?1 AND video_bytes IS NOT NULL",
                        [digest.as_slice()],
                        |_| Ok(()),
                    )
                    .optional()?
                    .is_some())
            })
            .await
    }

    async fn kept_video_bytes(&self) -> Result<u64, MediaError> {
        let total: i64 = self
            .writer
            .cache_write(|tx| -> Result<_, MediaError> {
                Ok(tx.query_row(
                    "SELECT coalesce(sum(video_bytes),0) FROM files WHERE video_bytes IS NOT NULL",
                    [],
                    |row| row.get(0),
                )?)
            })
            .await?;
        u64::try_from(total).map_err(|_| MediaError::InvalidData)
    }
}

#[cfg(test)]
mod tests {
    //! Which finished streams the space keeps.
    use super::VideoSpace;

    #[test]
    fn a_stream_is_kept_only_when_it_fits_the_space_alone() {
        let space = VideoSpace::default();
        space.set(512);
        assert!(space.keeps(512));
        assert!(space.keeps(0));
        assert!(!space.keeps(513));
    }

    #[test]
    fn nothing_is_kept_while_the_space_is_off() {
        let space = VideoSpace::default();
        assert!(!space.keeps(0));
        assert!(!space.keeps(1));
    }
}
