//! Saved camera images in the local profile. Saving and removing a copy never changes
//! what a running camera publishes. The current background has its own durable value.

use crate::{ClientError, ClientHandle, MAX_CAMERA_IMAGE_BYTES, StorageError};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use rusqlite::OptionalExtension;
use sha2::{Digest, Sha256};
use std::sync::Arc;

/// Maximum number of saved images per profile. A full library never evicts an image.
pub const MAX_SAVED_CAMERA_IMAGES: u8 = 8;

/// Content identity for a local image. Neither a filename nor an account identifier.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct CameraImageId([u8; 32]);

impl CameraImageId {
    /// Hash encoded bytes on a blocking worker, outside the UI and capture threads.
    #[must_use]
    pub fn of(bytes: &[u8]) -> Self {
        Self(Sha256::digest(bytes).into())
    }

    pub(crate) fn bytes(self) -> [u8; 32] {
        self.0
    }

    pub(crate) fn from_bytes(bytes: [u8; 32]) -> Self {
        Self(bytes)
    }

    fn key(self) -> String {
        format!("camera.image.v1.{}", URL_SAFE_NO_PAD.encode(self.0))
    }
}

impl ClientHandle {
    /// Local image identities in import order. Read one at a time to bound decoding memory.
    /// # Errors
    /// Returns a closed client or a storage error.
    pub async fn saved_camera_images(&self) -> Result<Vec<CameraImageId>, ClientError> {
        if self.is_closed() {
            return Err(ClientError::Closed);
        }
        let registry = self.inner.registry.clone();
        // On the SDK's runtime: a foreign caller's executor has no blocking pool.
        self.dispatch(async move {
            let images = registry
                .readers
                .query(registry.path.clone(), |db| {
                    let mut query = db.prepare(
                        "SELECT key FROM settings WHERE key GLOB 'camera.image.v1.*'
                 ORDER BY rowid LIMIT ?1",
                    )?;
                    let mut rows = query.query([MAX_SAVED_CAMERA_IMAGES])?;
                    let mut images = Vec::new();
                    while let Some(row) = rows.next()? {
                        let key: String = row.get(0)?;
                        if let Some(encoded) = key.strip_prefix("camera.image.v1.")
                            && let Ok(bytes) = URL_SAFE_NO_PAD.decode(encoded)
                            && let Ok(id) = bytes.try_into()
                        {
                            images.push(CameraImageId(id));
                        }
                    }
                    Ok(images)
                })
                .await
                .map_err(StorageError::from)?;
            Ok(images)
        })
        .await
    }

    /// Reads a saved copy for selection. Missing images never resolve to another image.
    /// # Errors
    /// Returns a closed client or a storage error.
    pub async fn saved_camera_image(
        &self,
        id: CameraImageId,
    ) -> Result<Option<Arc<[u8]>>, ClientError> {
        if self.is_closed() {
            return Err(ClientError::Closed);
        }
        let registry = self.inner.registry.clone();
        self.dispatch(async move {
            let image = registry
                .readers
                .query(registry.path.clone(), move |db| {
                    let size = i64::try_from(MAX_CAMERA_IMAGE_BYTES).unwrap_or(i64::MAX);
                    let bytes: Option<Vec<u8>> = db.query_row(
                    "SELECT value FROM settings WHERE key=?1 AND length(value) BETWEEN 1 AND ?2",
                    rusqlite::params![id.key(), size],
                    |row| row.get(0),
                )
                .optional()?;
                    Ok(bytes
                        .filter(|data| CameraImageId::of(data) == id)
                        .map(Arc::from))
                })
                .await
                .map_err(StorageError::from)?;
            Ok(image)
        })
        .await
    }

    /// Saves a validated image without replacing earlier imports. Reimports are idempotent.
    /// Returns no identifier if the library is full.
    /// # Errors
    /// Returns an invalid size, closed client or storage error.
    pub async fn save_camera_image(
        &self,
        bytes: Arc<[u8]>,
    ) -> Result<Option<CameraImageId>, ClientError> {
        if !(1..=MAX_CAMERA_IMAGE_BYTES).contains(&bytes.len()) {
            return Err(ClientError::Configuration);
        }
        let registry = self.inner.registry.clone();
        self.dispatch(async move {
            let id = tokio::task::spawn_blocking({
                let bytes = bytes.clone();
                move || CameraImageId::of(&bytes)
            })
            .await
            .map_err(|_| ClientError::Executor)?;
            registry
                .writer
                .write(move |tx| -> Result<_, StorageError> {
                    let key = id.key();
                    let (present, count): (bool, i64) = tx.query_row(
                        "SELECT EXISTS(SELECT 1 FROM settings WHERE key=?1), count(*)
                         FROM settings WHERE key GLOB 'camera.image.v1.*'",
                        [&key],
                        |row| Ok((row.get(0)?, row.get(1)?)),
                    )?;
                    if present {
                        return Ok(Some(id));
                    }
                    if count >= i64::from(MAX_SAVED_CAMERA_IMAGES) {
                        return Ok(None);
                    }
                    tx.execute(
                        "INSERT INTO settings(key,value) VALUES(?1,?2)",
                        rusqlite::params![key, bytes.as_ref()],
                    )?;
                    Ok(Some(id))
                })
                .await
                .map_err(Into::into)
        })
        .await
    }

    /// Removes a library copy. An active effect keeps its own copy until changed.
    /// # Errors
    /// Returns a closed client or a storage error.
    pub async fn remove_camera_image(&self, id: CameraImageId) -> Result<(), ClientError> {
        let registry = self.inner.registry.clone();
        self.dispatch(async move {
            registry
                .writer
                .write(move |tx| -> Result<(), StorageError> {
                    tx.execute("DELETE FROM settings WHERE key=?1", [id.key()])?;
                    Ok(())
                })
                .await
                .map_err(Into::into)
        })
        .await
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Client, ClientConfig, DataRoot, secret::test_store::ScriptedSecretStore};

    #[test]
    fn full_gallery_keeps_every_image_and_accepts_duplicates_and_removal() {
        let directory = tempfile::tempdir().unwrap();
        let client = Client::open(
            DataRoot::new(directory.path()),
            Arc::new(ScriptedSecretStore::default()),
            ClientConfig::default(),
        )
        .unwrap();
        let handle = client.handle();
        client
            .block_on(async {
                assert!(handle.save_camera_image(Arc::from([])).await.is_err());
                let mut ids = Vec::new();
                for byte in 0..MAX_SAVED_CAMERA_IMAGES {
                    let id = handle
                        .save_camera_image(Arc::from([byte]))
                        .await
                        .unwrap()
                        .unwrap();
                    ids.push(id);
                }
                assert_eq!(
                    handle.save_camera_image(Arc::from([0])).await.unwrap(),
                    Some(ids[0])
                );
                assert_eq!(
                    handle.save_camera_image(Arc::from([255])).await.unwrap(),
                    None
                );
                assert_eq!(handle.saved_camera_images().await.unwrap(), ids);
                handle.remove_camera_image(ids[0]).await.unwrap();
                assert!(
                    handle
                        .save_camera_image(Arc::from([255]))
                        .await
                        .unwrap()
                        .is_some()
                );
                assert!(handle.saved_camera_image(ids[0]).await.unwrap().is_none());
            })
            .unwrap();
    }
}
