//! Immutable encoded-file installation and pinned reads; orphan scanning and reference authorization live elsewhere.

use super::{
    MediaData, MediaError, MediaStore,
    index::Reference,
    stream::{Instance, Verified},
};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::{Read, Write},
    path::Path,
    sync::Arc,
};

#[cfg(test)]
pub(super) type ReadProbe = Arc<dyn Fn([u8; 32]) + Send + Sync>;

#[cfg(test)]
pub(super) fn install(root: &crate::DataRoot, bytes: &[u8]) -> Result<[u8; 32], MediaError> {
    install_checked(
        root,
        bytes,
        &super::pins::ReadPins::default(),
        &Verified::default(),
    )
    .map(|(digest, _)| digest)
}

fn install_checked(
    root: &crate::DataRoot,
    bytes: &[u8],
    pins: &super::pins::ReadPins,
    verified: &Verified,
) -> Result<([u8; 32], Option<Instance>), MediaError> {
    let digest: [u8; 32] = Sha256::digest(bytes).into();
    let path = root.media_content(&digest);
    let parent = path.parent().ok_or(MediaError::InvalidData)?;
    crate::private_fs::staging_directory(parent)?;
    if path.exists() {
        if let Some(inst) = Instance::of(&path)
            && inst.length_bytes == bytes.len() as u64
            && verified.knows(digest, inst)
        {
            return Ok((digest, Some(inst)));
        }
        if read_hashed(&path, digest).is_ok_and(|existing| existing.as_ref() == bytes) {
            let inst = Instance::of(&path);
            if let Some(inst) = inst {
                verified.trust(digest, inst);
            }
            return Ok((digest, inst));
        }
        if pins.contains(&digest) {
            return Err(MediaError::Unavailable);
        }
        unlink(&path)?;
    }
    let temporary = path.with_extension("partial");
    let mut file = crate::private_fs::staged_file(&temporary)?;
    file.set_len(0).map_err(|_| MediaError::Filesystem)?;
    file.write_all(bytes)
        .and_then(|()| file.sync_all())
        .map_err(|_| MediaError::Filesystem)?;
    drop(file);
    fs::rename(&temporary, &path).map_err(|_| MediaError::Filesystem)?;
    let inst = Instance::of(&path);
    if let Some(inst) = inst {
        verified.trust(digest, inst);
    }
    Ok((digest, inst))
}

fn read_hashed(path: &Path, digest: [u8; 32]) -> Result<Arc<[u8]>, MediaError> {
    if fs::symlink_metadata(path)
        .map_err(|_| MediaError::Unavailable)?
        .file_type()
        .is_symlink()
    {
        return Err(MediaError::InvalidData);
    }
    if fs::metadata(path)
        .map_err(|_| MediaError::Unavailable)?
        .len()
        > 100 * 1024 * 1024
    {
        return Err(MediaError::TooLarge);
    }
    let bytes = fs::read(path).map_err(|_| MediaError::Unavailable)?;
    if <[u8; 32]>::from(Sha256::digest(&bytes)) != digest {
        return Err(MediaError::InvalidData);
    }
    Ok(bytes.into())
}

/// Reads `digest`'s content file, reusing `verified` / `stored_check` when the open file's
/// `(length, mtime)` instance matches a prior SHA-256 check, and hashing otherwise.
fn read_verified(
    path: &Path,
    digest: [u8; 32],
    verified: &Verified,
    stored_check: Option<Instance>,
) -> Result<(Arc<[u8]>, Option<Instance>), MediaError> {
    let symlink_meta = fs::symlink_metadata(path).map_err(|_| MediaError::Unavailable)?;
    if symlink_meta.file_type().is_symlink() {
        return Err(MediaError::InvalidData);
    }
    if symlink_meta.len() > 100 * 1024 * 1024 {
        return Err(MediaError::TooLarge);
    }
    let mut file = File::open(path).map_err(|_| MediaError::Unavailable)?;
    let before_meta = file.metadata().map_err(|_| MediaError::Unavailable)?;
    if before_meta.len() > 100 * 1024 * 1024 {
        return Err(MediaError::TooLarge);
    }
    let current = Instance::from_metadata(&before_meta);
    let already_known = current.is_some_and(|inst| verified.knows(digest, inst));
    let trusted = already_known || current.is_some_and(|inst| stored_check == Some(inst));
    let capacity = usize::try_from(before_meta.len()).unwrap_or(0);
    let mut bytes = Vec::with_capacity(capacity);
    file.read_to_end(&mut bytes)
        .map_err(|_| MediaError::Unavailable)?;
    if bytes.len() > 100 * 1024 * 1024 {
        return Err(MediaError::TooLarge);
    }
    let unchanged = trusted
        && current.is_some_and(|inst| bytes.len() as u64 == inst.length_bytes)
        && file
            .metadata()
            .ok()
            .and_then(|meta| Instance::from_metadata(&meta))
            == current;
    if unchanged {
        if let Some(inst) = current
            && !already_known
        {
            verified.trust(digest, inst);
        }
        let persist = current.filter(|inst| stored_check != Some(*inst));
        return Ok((bytes.into(), persist));
    }
    if <[u8; 32]>::from(Sha256::digest(&bytes)) != digest {
        return Err(MediaError::InvalidData);
    }
    let after = file
        .metadata()
        .ok()
        .and_then(|meta| Instance::from_metadata(&meta))
        .filter(|inst| bytes.len() as u64 == inst.length_bytes);
    if let Some(inst) = after {
        verified.trust(digest, inst);
    }
    Ok((bytes.into(), after))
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
        stored_check: Option<Instance>,
        pin: super::pins::ReadPin,
        permit: tokio::sync::OwnedSemaphorePermit,
    ) -> Result<
        (
            MediaData,
            Option<Instance>,
            tokio::sync::OwnedSemaphorePermit,
        ),
        MediaError,
    > {
        let path = self.root.media_content(&reference.digest);
        let lease = Arc::clone(&self.lease);
        let verified = self.verified.clone();
        #[cfg(test)]
        let probe = self
            .read_probe
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .clone();
        let ((bytes, checked), permit) = tokio::task::spawn_blocking(move || {
            let (_lease, _pin) = (lease, pin);
            #[cfg(test)]
            if let Some(probe) = probe {
                probe(reference.digest);
            }
            let result = read_verified(&path, reference.digest, &verified, stored_check)?;
            Ok::<_, MediaError>((result, permit))
        })
        .await
        .map_err(|_| MediaError::TaskStopped)??;
        Ok((
            MediaData {
                bytes,
                content_type: reference.content_type,
                range: reference.range,
            },
            checked,
            permit,
        ))
    }

    /// The caller holds the media gate until the installed file has a committed grant.
    #[cfg(test)]
    pub(super) async fn install(&self, bytes: Arc<[u8]>) -> Result<[u8; 32], MediaError> {
        self.install_with_instance(bytes)
            .await
            .map(|(digest, _)| digest)
    }

    /// Installs `bytes` and returns both its digest and verified file instance.
    pub(super) async fn install_with_instance(
        &self,
        bytes: Arc<[u8]>,
    ) -> Result<([u8; 32], Option<Instance>), MediaError> {
        let root = self.root.clone();
        let lease = Arc::clone(&self.lease);
        let pins = self.pins.clone();
        let verified = self.verified.clone();
        tokio::task::spawn_blocking(move || {
            let _lease = lease;
            install_checked(&root, &bytes, &pins, &verified)
        })
        .await
        .map_err(|_| MediaError::TaskStopped)?
    }

    /// Installs a batch of small encoded files (such as an emoji page) in one blocking hop.
    pub(super) async fn install_batch(
        &self,
        items: Vec<Vec<u8>>,
    ) -> Result<Vec<([u8; 32], Option<Instance>)>, MediaError> {
        let root = self.root.clone();
        let lease = Arc::clone(&self.lease);
        let pins = self.pins.clone();
        let verified = self.verified.clone();
        tokio::task::spawn_blocking(move || {
            let _lease = lease;
            let mut installed = Vec::with_capacity(items.len());
            for bytes in items {
                installed.push(install_checked(&root, &bytes, &pins, &verified)?);
            }
            Ok(installed)
        })
        .await
        .map_err(|_| MediaError::TaskStopped)?
    }
}
