//! Bounded idle SQLite handles. The path fence covers opening, reading, returning and
//! closing a handle, so replacement can drain one database without stopping the others.

use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::{Arc, Weak},
    time::{Duration, Instant},
};

use rusqlite::Connection;
use tokio::sync::{OwnedRwLockReadGuard, RwLock};

pub(super) const IDLE_TTL: Duration = Duration::from_secs(30);
const MAX_TOTAL_IDLE: usize = 16;

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) struct FileIdentity(u64, u64);

#[cfg(unix)]
pub(super) fn file_identity(path: &Path) -> Option<FileIdentity> {
    use std::os::unix::fs::MetadataExt;
    let meta = std::fs::metadata(path).ok()?;
    Some(FileIdentity(meta.dev(), meta.ino()))
}

#[cfg(windows)]
pub(super) fn file_identity(path: &Path) -> Option<FileIdentity> {
    let file = std::fs::File::open(path).ok()?;
    let info = winapi_util::file::information(&file).ok()?;
    Some(FileIdentity(info.volume_serial_number(), info.file_index()))
}

#[cfg(not(any(unix, windows)))]
pub(super) fn file_identity(_: &Path) -> Option<FileIdentity> {
    None
}

pub(super) struct IdleConnection {
    pub connection: Connection,
    pub path: PathBuf,
    pub gate: Arc<RwLock<()>>,
    pub identity: FileIdentity,
    pub last_used: Instant,
}

/// Close the connection before releasing the shared guard. Even a close initiated by
/// another path's LRU eviction must finish before replacement on Windows.
pub(super) struct Retired {
    _entry: IdleConnection,
    _guard: OwnedRwLockReadGuard<()>,
}

#[derive(Default)]
pub(super) struct IdlePool {
    paths: HashMap<PathBuf, Weak<RwLock<()>>>,
    pub connections: Vec<IdleConnection>,
}

impl IdlePool {
    pub fn gate(&mut self, path: &Path) -> Arc<RwLock<()>> {
        if let Some(gate) = self.paths.get(path).and_then(Weak::upgrade) {
            return gate;
        }
        self.paths.retain(|_, gate| gate.strong_count() != 0);
        let gate = Arc::new(RwLock::new(()));
        self.paths.insert(path.to_owned(), Arc::downgrade(&gate));
        gate
    }

    pub fn take(&mut self, path: &Path) -> Option<IdleConnection> {
        let index = self
            .connections
            .iter()
            .rposition(|entry| entry.path == path)?;
        Some(self.connections.remove(index))
    }

    /// Entries are ordered by the last successful return. Never wait on another
    /// path's gate with the pool mutex held, its exclusive owner drains it instead.
    pub fn retire(&mut self, shutdown: bool) -> Vec<Retired> {
        let mut retired = Vec::new();
        let now = Instant::now();
        let mut index = 0;
        while let Some(entry) = self.connections.get(index) {
            if !shutdown
                && self.connections.len() < MAX_TOTAL_IDLE
                && now.saturating_duration_since(entry.last_used) <= IDLE_TTL
            {
                break;
            }
            if let Ok(guard) = Arc::clone(&entry.gate).try_read_owned() {
                retired.push(Retired {
                    _entry: self.connections.remove(index),
                    _guard: guard,
                });
            } else {
                index += 1;
            }
        }
        retired
    }

    pub fn put(&mut self, entry: IdleConnection) -> (Vec<Retired>, Option<IdleConnection>) {
        let retired = self.retire(false);
        if self.connections.len() == MAX_TOTAL_IDLE {
            return (retired, Some(entry));
        }
        self.connections.push(entry);
        (retired, None)
    }
}
