//! Immutable encoded-file installation and pinned reads; orphan scanning and reference authorization live elsewhere.

use super::{MediaData, MediaError, MediaStore, index::Reference};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::{Read, Write},
    path::{Path, PathBuf},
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
    if let Some(staged) = stage(root, digest, bytes)? {
        staged.publish(root, pins)?;
    }
    Ok(digest)
}

/// A private, synced file. No existing content is disturbed until publication under the gate.
pub(super) struct Staged {
    digest: [u8; 32],
    temporary: PathBuf,
}

/// The caller holds the gate or a digest pin until publication, including during collection.
pub(super) fn stage(
    root: &crate::DataRoot,
    digest: [u8; 32],
    bytes: &[u8],
) -> Result<Option<Staged>, MediaError> {
    let path = root.media_content(&digest);
    if read_bounded(&path, digest, bytes.len()).is_ok() {
        return Ok(None);
    }
    crate::private_fs::staging_directory(path.parent().ok_or(MediaError::InvalidData)?)?;
    let seq = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let temporary = path.with_extension(format!("partial.{seq}"));
    let mut file = crate::private_fs::staged_file(&temporary)?;
    let result = file
        .set_len(0)
        .and_then(|()| file.write_all(bytes))
        .and_then(|()| file.sync_all());
    drop(file);
    if result.is_err() {
        let _ = unlink(&temporary);
        return Err(MediaError::Filesystem);
    }
    Ok(Some(Staged { digest, temporary }))
}

impl Staged {
    pub(super) fn publish(
        self,
        root: &crate::DataRoot,
        pins: &super::pins::ReadPins,
    ) -> Result<(), MediaError> {
        let path = root.media_content(&self.digest);
        if path.try_exists().map_err(|_| MediaError::Filesystem)? && pins.contains(&self.digest) {
            let _ = unlink(&self.temporary);
            return Err(MediaError::Unavailable);
        }
        if fs::rename(&self.temporary, &path).is_err() {
            let _ = unlink(&self.temporary);
            return Err(MediaError::Filesystem);
        }
        Ok(())
    }
}

/// Reads `path` with strict symlink rejection, bounded allocation (immune to mid-read growth),
/// and full SHA-256 verification against `digest`.
pub(super) fn read_hashed(path: &Path, digest: [u8; 32]) -> Result<Arc<[u8]>, MediaError> {
    read_bounded(path, digest, MAX_MEDIA_BYTES)
}

fn read_bounded(
    path: &Path,
    digest: [u8; 32],
    limit_bytes: usize,
) -> Result<Arc<[u8]>, MediaError> {
    let symlink_meta = fs::symlink_metadata(path).map_err(|_| MediaError::Unavailable)?;
    if !symlink_meta.is_file() {
        return Err(MediaError::InvalidData);
    }
    if symlink_meta.len() > limit_bytes as u64 {
        return Err(MediaError::TooLarge);
    }
    let file = File::open(path).map_err(|_| MediaError::Unavailable)?;
    let open_meta = file.metadata().map_err(|_| MediaError::Unavailable)?;
    if open_meta.len() > limit_bytes as u64 {
        return Err(MediaError::TooLarge);
    }
    let length = usize::try_from(open_meta.len()).map_err(|_| MediaError::TooLarge)?;
    let mut bytes = std::iter::repeat_n(0_u8, length).collect::<Arc<[u8]>>();
    // Read directly into the result. A one-byte probe detects growth without growing the buffer.
    let mut file = file;
    file.read_exact(Arc::get_mut(&mut bytes).ok_or(MediaError::InvalidData)?)
        .map_err(|_| MediaError::Unavailable)?;
    if file.read(&mut [0]).map_err(|_| MediaError::Unavailable)? != 0 {
        return Err(if length == limit_bytes {
            MediaError::TooLarge
        } else {
            MediaError::InvalidData
        });
    }
    if content_digest(&bytes) != digest {
        return Err(MediaError::InvalidData);
    }
    Ok(bytes)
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
        small: bool,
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
            let bytes = if small {
                read_bounded(
                    &path,
                    reference.digest,
                    papo_api::media::SMALL_VISUAL_LIMIT_BYTES,
                )?
            } else {
                read_hashed(&path, reference.digest)?
            };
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
}
