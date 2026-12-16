//! Immutable encoded-file installation and pinned reads; orphan scanning and reference authorization live elsewhere.

use super::{MediaData, MediaError, MediaStore, index::Reference};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::{Read, Write},
    path::Path,
    sync::{
        Arc,
        atomic::{AtomicU64, Ordering},
    },
};

const MAX_MEDIA_BYTES: usize = 100 * 1024 * 1024;
static TEMP_SEQ: AtomicU64 = AtomicU64::new(0);

#[cfg(test)]
pub(super) type ReadProbe = Arc<dyn Fn([u8; 32]) + Send + Sync>;

#[cfg(test)]
pub(super) fn install(root: &crate::DataRoot, bytes: &[u8]) -> Result<[u8; 32], MediaError> {
    install_checked(root, bytes, &super::pins::ReadPins::default())
}

pub(super) fn content_digest(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}

fn install_checked(
    root: &crate::DataRoot,
    bytes: &[u8],
    pins: &super::pins::ReadPins,
) -> Result<[u8; 32], MediaError> {
    let digest = content_digest(bytes);
    let path = root.media_content(&digest);
    let parent = path.parent().ok_or(MediaError::InvalidData)?;
    crate::private_fs::staging_directory(parent)?;
    if path.exists() {
        if read_hashed(&path, digest).is_ok_and(|existing| existing.as_ref() == bytes) {
            return Ok(digest);
        }
        if pins.contains(&digest) {
            return Err(MediaError::Unavailable);
        }
        unlink(&path)?;
    }
    let seq = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let temporary = path.with_extension(format!("partial.{seq}"));
    let mut file = crate::private_fs::staged_file(&temporary)?;
    let write_result = file
        .set_len(0)
        .and_then(|()| file.write_all(bytes))
        .and_then(|()| file.sync_all());
    drop(file);
    if write_result.is_err() {
        let _ = unlink(&temporary);
        return Err(MediaError::Filesystem);
    }
    if fs::rename(&temporary, &path).is_err() {
        let _ = unlink(&temporary);
        return Err(MediaError::Filesystem);
    }
    Ok(digest)
}

/// Reads `path` with strict symlink rejection, bounded allocation (immune to mid-read growth),
/// and full SHA-256 verification against `digest`.
pub(super) fn read_hashed(path: &Path, digest: [u8; 32]) -> Result<Arc<[u8]>, MediaError> {
    let symlink_meta = fs::symlink_metadata(path).map_err(|_| MediaError::Unavailable)?;
    if symlink_meta.file_type().is_symlink() {
        return Err(MediaError::InvalidData);
    }
    if symlink_meta.len() > MAX_MEDIA_BYTES as u64 {
        return Err(MediaError::TooLarge);
    }
    let file = File::open(path).map_err(|_| MediaError::Unavailable)?;
    let open_meta = file.metadata().map_err(|_| MediaError::Unavailable)?;
    if open_meta.len() > MAX_MEDIA_BYTES as u64 {
        return Err(MediaError::TooLarge);
    }
    let capacity = usize::try_from(open_meta.len())
        .unwrap_or(0)
        .min(MAX_MEDIA_BYTES);
    let mut bytes = Vec::with_capacity(capacity);
    file.take((MAX_MEDIA_BYTES + 1) as u64)
        .read_to_end(&mut bytes)
        .map_err(|_| MediaError::Unavailable)?;
    if bytes.len() > MAX_MEDIA_BYTES {
        return Err(MediaError::TooLarge);
    }
    if content_digest(&bytes) != digest {
        return Err(MediaError::InvalidData);
    }
    Ok(bytes.into())
}

pub(super) fn unlink(path: &Path) -> Result<(), MediaError> {
    match fs::remove_file(path) {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(_) => Err(MediaError::Filesystem),
    }
}

impl MediaStore {
    pub(super) async fn read_reference(
        &self,
        reference: Reference,
        pin: super::pins::ReadPin,
        permit: tokio::sync::OwnedSemaphorePermit,
    ) -> Result<(MediaData, tokio::sync::OwnedSemaphorePermit), MediaError> {
        let path = self.root.media_content(&reference.digest);
        let lease = Arc::clone(&self.lease);
        #[cfg(test)]
        let probe = self
            .read_probe
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .clone();
        let (bytes, permit) = tokio::task::spawn_blocking(move || {
            let (_lease, _pin) = (lease, pin);
            #[cfg(test)]
            if let Some(probe) = probe {
                probe(reference.digest);
            }
            let bytes = read_hashed(&path, reference.digest)?;
            Ok::<_, MediaError>((bytes, permit))
        })
        .await
        .map_err(|_| MediaError::TaskStopped)??;
        Ok((
            MediaData {
                bytes,
                content_type: reference.content_type,
                range: reference.range,
            },
            permit,
        ))
    }

    /// Installs `bytes` into the content-addressed store and verifies/replaces damaged files.
    pub(super) async fn install(&self, bytes: Arc<[u8]>) -> Result<[u8; 32], MediaError> {
        let root = self.root.clone();
        let lease = Arc::clone(&self.lease);
        let pins = self.pins.clone();
        let digest = tokio::task::spawn_blocking(move || {
            let _lease = lease;
            install_checked(&root, &bytes, &pins)
        })
        .await
        .map_err(|_| MediaError::TaskStopped)??;
        // Written from bytes just hashed to it: a range stream need not re-hash this file.
        self.verified
            .record(digest, &self.root.media_content(&digest));
        Ok(digest)
    }

    /// Installs a batch of small encoded files (such as an emoji page) in one blocking hop.
    pub(super) async fn install_batch(
        &self,
        items: Vec<Vec<u8>>,
    ) -> Result<Vec<[u8; 32]>, MediaError> {
        let root = self.root.clone();
        let lease = Arc::clone(&self.lease);
        let pins = self.pins.clone();
        tokio::task::spawn_blocking(move || {
            let _lease = lease;
            let mut installed = Vec::with_capacity(items.len());
            for bytes in items {
                installed.push(install_checked(&root, &bytes, &pins)?);
            }
            Ok(installed)
        })
        .await
        .map_err(|_| MediaError::TaskStopped)?
    }
}
