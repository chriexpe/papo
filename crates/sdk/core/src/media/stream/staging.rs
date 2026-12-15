//! The files a stream reads: the private partial file a download writes at the offsets it
//! receives, its promotion into content-addressed storage once every byte is in, and the
//! once-per-file check that a held file still matches its digest. Ported from the streaming
//! staging of `8bad170c` (the Android FFI branch), reconciled with this media store.
//!
//! A partial file is named `<prefix>/<64 hex>.partial` like an interrupted install, so the
//! orphan collector removes one a crash left behind. Hashing reads a file in bounded pieces,
//! never whole.

use super::super::{MediaError, MediaStore, files::unlink, pins::ReadPins};
use crate::DataRoot;
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    fs::{self, File},
    io::{Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
    sync::{
        Arc, Mutex, PoisonError,
        atomic::{AtomicU64, Ordering},
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};

/// The piece a hash or a copy reads at a time.
const HASH_PIECE_BYTES: usize = 1024 * 1024;

static NEXT_PARTIAL: AtomicU64 = AtomicU64::new(1);

/// The owner of a stream's unpublished partial file: removed when dropped, unless promoted.
pub(super) struct Partial {
    path: PathBuf,
    armed: bool,
}

impl Partial {
    /// A new empty partial file under `root`'s media folder, named from `seed`.
    pub(super) fn create(root: &DataRoot, seed: &[u8]) -> Result<Self, MediaError> {
        let mut name = Sha256::new();
        name.update(seed);
        name.update(std::process::id().to_le_bytes());
        name.update(NEXT_PARTIAL.fetch_add(1, Ordering::Relaxed).to_le_bytes());
        let digest: [u8; 32] = name.finalize().into();
        let path = root.media_content(&digest).with_extension("partial");
        let parent = path.parent().ok_or(MediaError::InvalidData)?;
        crate::private_fs::staging_directory(parent)?;
        drop(crate::private_fs::new_staged_temp_file(&path)?);
        Ok(Self { path, armed: true })
    }

    pub(super) fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for Partial {
    fn drop(&mut self) {
        if self.armed {
            let _ = fs::remove_file(&self.path);
        }
    }
}

/// Writes `bytes` at `offset` of the file at `path`. Blocking.
pub(super) fn write_at(path: &Path, offset: u64, bytes: &[u8]) -> Result<(), MediaError> {
    let mut file = fs::OpenOptions::new()
        .write(true)
        .open(path)
        .map_err(|_| MediaError::Filesystem)?;
    file.seek(SeekFrom::Start(offset))
        .and_then(|_| file.write_all(bytes))
        .map_err(|_| MediaError::Filesystem)
}

/// Reads `[offset, end)` of the file at `path`. Blocking.
pub(super) fn read_at(path: &Path, offset: u64, end: u64) -> Result<Vec<u8>, MediaError> {
    let length =
        usize::try_from(end.saturating_sub(offset)).map_err(|_| MediaError::InvalidData)?;
    let mut file = File::open(path).map_err(|_| MediaError::Unavailable)?;
    let mut bytes = vec![0; length];
    file.seek(SeekFrom::Start(offset))
        .and_then(|_| file.read_exact(&mut bytes))
        .map_err(|_| MediaError::Unavailable)?;
    Ok(bytes)
}

/// The SHA-256 of the file at `path`, read in bounded pieces. Blocking.
pub(super) fn hash_file(path: &Path) -> Result<[u8; 32], MediaError> {
    let mut file = File::open(path).map_err(|_| MediaError::Unavailable)?;
    let mut hasher = Sha256::new();
    let mut piece = vec![0; HASH_PIECE_BYTES];
    loop {
        let read = file.read(&mut piece).map_err(|_| MediaError::Unavailable)?;
        if read == 0 {
            return Ok(hasher.finalize().into());
        }
        hasher.update(&piece[..read]);
    }
}

/// Moves a complete partial file to `digest`'s content path. An existing file there stays when
/// it holds the same bytes; a different one is replaced unless a reader pins it. On failure the
/// partial file stays where it is, still readable. Blocking.
pub(super) fn promote(
    root: &DataRoot,
    partial: &mut Partial,
    digest: [u8; 32],
    pins: &ReadPins,
) -> Result<PathBuf, MediaError> {
    let target = root.media_content(&digest);
    let parent = target.parent().ok_or(MediaError::InvalidData)?;
    crate::private_fs::staging_directory(parent)?;
    if target.exists() {
        if hash_file(&target).is_ok_and(|held| held == digest) {
            return Ok(target);
        }
        if pins.contains(&digest) {
            return Err(MediaError::Unavailable);
        }
        unlink(&target)?;
    }
    fs::rename(partial.path(), &target).map_err(|_| MediaError::Filesystem)?;
    partial.armed = false;
    Ok(target)
}

/// What a content file looked like when its bytes were last checked against its digest: a file
/// replaced or rewritten since reads as another instance and is checked again.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(in crate::media) struct Instance {
    pub(in crate::media) length_bytes: u64,
    modified: SystemTime,
}

impl Instance {
    /// As the media index stores it: the length, and the modification time in nanoseconds
    /// since the Unix epoch. None for a time it cannot hold.
    pub(in crate::media) fn stored(self) -> Option<(i64, i64)> {
        let modified_ns = self.modified.duration_since(UNIX_EPOCH).ok()?.as_nanos();
        Some((
            i64::try_from(self.length_bytes).ok()?,
            i64::try_from(modified_ns).ok()?,
        ))
    }

    /// The instance the media index stored as [`Instance::stored`].
    pub(in crate::media) fn from_stored(length_bytes: i64, modified_ns: i64) -> Option<Self> {
        Some(Self {
            length_bytes: u64::try_from(length_bytes).ok()?,
            modified: UNIX_EPOCH
                .checked_add(Duration::from_nanos(u64::try_from(modified_ns).ok()?))?,
        })
    }

    pub(in crate::media) fn of(path: &Path) -> Option<Self> {
        let metadata = fs::metadata(path).ok()?;
        Self::from_metadata(&metadata)
    }

    pub(in crate::media) fn from_metadata(metadata: &fs::Metadata) -> Option<Self> {
        Some(Self {
            length_bytes: metadata.len(),
            modified: metadata.modified().ok()?,
        })
    }
}

/// The content files whose bytes were checked against their digest this launch, as they were.
#[derive(Clone, Default)]
pub(in crate::media) struct Verified(Arc<Mutex<HashMap<[u8; 32], Instance>>>);

impl Verified {
    #[cfg(test)]
    pub(in crate::media) fn usage(&self) -> (usize, usize) {
        let entries = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        (
            entries.len(),
            entries.capacity() * size_of::<([u8; 32], Instance)>(),
        )
    }

    /// Physical retirement also retires the identity we verified for this path.
    pub(in crate::media) fn unlink_content(
        &self,
        digest: &[u8; 32],
        path: &Path,
    ) -> Result<(), MediaError> {
        unlink(path)?;
        let mut entries = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        if entries.remove(digest).is_some() && entries.len().saturating_mul(4) < entries.capacity()
        {
            entries.shrink_to_fit();
        }
        Ok(())
    }

    /// Whether this launch already checked `digest`'s file as `instance`.
    pub(in crate::media) fn knows(&self, digest: [u8; 32], instance: Instance) -> bool {
        self.0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .get(&digest)
            == Some(&instance)
    }

    /// `digest`'s file is `instance`, which an earlier launch checked against its digest.
    pub(in crate::media) fn trust(&self, digest: [u8; 32], instance: Instance) {
        self.0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .insert(digest, instance);
    }

    /// `digest`'s file at `path` was just written from bytes hashed to it.
    pub(in crate::media) fn record(&self, digest: [u8; 32], path: &Path) {
        if let Some(instance) = Instance::of(path) {
            self.0
                .lock()
                .unwrap_or_else(PoisonError::into_inner)
                .insert(digest, instance);
        }
    }

    /// Whether `digest`'s file at `path` holds its bytes: known from an earlier check of this
    /// same file, else hashed now in bounded pieces. Blocking.
    pub(in crate::media) fn check(
        &self,
        digest: [u8; 32],
        path: &Path,
    ) -> Result<bool, MediaError> {
        let instance = Instance::of(path).ok_or(MediaError::Unavailable)?;
        let known = self
            .0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .get(&digest)
            == Some(&instance);
        if known {
            return Ok(true);
        }
        let matches = hash_file(path)? == digest;
        if matches {
            self.record(digest, path);
        }
        Ok(matches)
    }
}

impl MediaStore {
    /// The content path of `digest`.
    pub(super) fn content_path(&self, digest: &[u8; 32]) -> PathBuf {
        self.root.media_content(digest)
    }
}
