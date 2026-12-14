//! What a held file was when its bytes last matched its digest, kept in the media index across
//! launches: a large kept video is hashed once, not at the first read of every launch. A file
//! replaced or rewritten since reads as another instance and is hashed again. Within a launch
//! `Verified` holds the same; hashing is `stream::staging`'s.

use super::stream::Instance;
use super::{MediaError, MediaStore};
use rusqlite::{OptionalExtension, params};
use std::path::PathBuf;

impl MediaStore {
    /// Whether held `digest`'s file at `path` holds its bytes, with its length when it does:
    /// trusted as the instance last checked, else hashed now (and that instance kept). Never an
    /// error for the index alone: without it, the file is hashed.
    /// # Errors
    /// Returns task failures.
    pub(super) async fn check_held(
        &self,
        digest: [u8; 32],
        path: PathBuf,
    ) -> Result<Option<u64>, MediaError> {
        let (verified, seen_path) = (self.verified.clone(), path.clone());
        let known = tokio::task::spawn_blocking(move || {
            Instance::of(&seen_path).filter(|seen| verified.knows(digest, *seen))
        })
        .await
        .map_err(|_| MediaError::TaskStopped)?;
        if let Some(known) = known {
            // Checked earlier this launch: neither the index nor a hash is asked again.
            return Ok(Some(known.length_bytes));
        }
        let stored = self.stored_check(digest).await.unwrap_or_else(|error| {
            log::debug!("a held file's last check was not read: {error}");
            None
        });
        let verified = self.verified.clone();
        let (sound, current) = tokio::task::spawn_blocking(move || {
            let current = Instance::of(&path);
            if let Some(current) = current
                && stored == Some(current)
            {
                verified.trust(digest, current);
            }
            (verified.check(digest, &path).unwrap_or(false), current)
        })
        .await
        .map_err(|_| MediaError::TaskStopped)?;
        let Some(current) = current.filter(|_| sound) else {
            return Ok(None);
        };
        if stored != Some(current) {
            self.keep_check(digest, current).await;
        }
        Ok(Some(current.length_bytes))
    }

    /// Keeps `instance` as what `digest`'s file was when its bytes last matched; a failure only
    /// costs a later launch a hash.
    pub(super) async fn keep_check(&self, digest: [u8; 32], instance: Instance) {
        let Some((length_bytes, modified_ns)) = instance.stored() else {
            return;
        };
        let kept = self
            .writer
            .cache_write(move |tx| -> Result<(), MediaError> {
                tx.execute(
                    "UPDATE files SET checked_bytes=?2,checked_modified_ns=?3 WHERE digest=?1",
                    params![digest.as_slice(), length_bytes, modified_ns],
                )?;
                Ok(())
            })
            .await;
        if let Err(error) = kept {
            log::debug!("a held file's check was not kept: {error}");
        }
    }

    async fn stored_check(&self, digest: [u8; 32]) -> Result<Option<Instance>, MediaError> {
        let stored: Option<(Option<i64>, Option<i64>)> = self
            .writer
            .cache_write(move |tx| -> Result<_, MediaError> {
                Ok(tx
                    .query_row(
                        "SELECT checked_bytes,checked_modified_ns FROM files WHERE digest=?1",
                        [digest.as_slice()],
                        |row| Ok((row.get(0)?, row.get(1)?)),
                    )
                    .optional()?)
            })
            .await?;
        Ok(match stored {
            Some((Some(length_bytes), Some(modified_ns))) => {
                Instance::from_stored(length_bytes, modified_ns)
            }
            _ => None,
        })
    }
}
