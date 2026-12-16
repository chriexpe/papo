//! Bounded blocking read connections with safe idle reuse; no read transaction survives its
//! query callback and no idle connection ever pins a WAL snapshot.

use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::{Arc, Condvar, Mutex},
    time::{Duration, Instant},
};

use rusqlite::{
    Connection, OpenFlags, Transaction,
    hooks::{AuthAction, AuthContext, Authorization},
};
use tokio::sync::{OwnedSemaphorePermit, Semaphore};

use super::WorkerError;
use crate::data_root::ProfileLease;

const IDLE_TTL: Duration = Duration::from_secs(30);
const MAX_TOTAL_IDLE: usize = 16;

struct IdleConnection {
    connection: Connection,
    last_used: Instant,
    #[cfg(unix)]
    identity: (u64, u64),
}

#[cfg(unix)]
fn file_identity(path: &Path) -> Option<(u64, u64)> {
    use std::os::unix::fs::MetadataExt;
    let meta = std::fs::metadata(path).ok()?;
    Some((meta.dev(), meta.ino()))
}

struct IdlePool {
    epoch: u64,
    connections: HashMap<PathBuf, Vec<IdleConnection>>,
    total: usize,
}

impl IdlePool {
    fn new() -> Self {
        Self {
            epoch: 0,
            connections: HashMap::new(),
            total: 0,
        }
    }

    fn prune_expired(&mut self, now: Instant) {
        self.connections.retain(|_, list| {
            let before = list.len();
            list.retain(|entry| now.saturating_duration_since(entry.last_used) <= IDLE_TTL);
            self.total = self.total.saturating_sub(before - list.len());
            !list.is_empty()
        });
    }

    fn evict_oldest(&mut self) {
        let oldest = self
            .connections
            .iter()
            .filter_map(|(path, list)| {
                list.iter()
                    .enumerate()
                    .min_by_key(|(_, entry)| entry.last_used)
                    .map(|(index, entry)| (path.clone(), index, entry.last_used))
            })
            .min_by_key(|(_, _, last_used)| *last_used);
        if let Some((path, index, _)) = oldest
            && let Some(list) = self.connections.get_mut(&path)
        {
            list.swap_remove(index);
            self.total = self.total.saturating_sub(1);
            if list.is_empty() {
                self.connections.remove(&path);
            }
        }
    }
}

/// Shared bound on active read connections; cancellation retains the permit until
/// the blocking query actually finishes. Connections never retain a WAL snapshot.
#[derive(Clone)]
pub struct ReadPool {
    inner: Arc<ReadFence>,
}

struct ReadFence {
    max_connections: usize,
    capacity: Arc<Semaphore>,
    active: Mutex<usize>,
    finished: Condvar,
    idle: Mutex<IdlePool>,
    _profile_lease: Option<Arc<ProfileLease>>,
}

struct ActiveRead {
    fence: Arc<ReadFence>,
    _permit: OwnedSemaphorePermit,
}

impl Drop for ActiveRead {
    fn drop(&mut self) {
        let mut active = self
            .fence
            .active
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        *active = active.saturating_sub(1);
        self.fence.finished.notify_all();
    }
}

impl Default for ReadPool {
    fn default() -> Self {
        Self::with_capacity(4, None)
    }
}

fn open_readonly(path: &Path) -> rusqlite::Result<Connection> {
    let mut connection = Connection::open_with_flags(
        path,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )?;
    connection.busy_timeout(Duration::ZERO)?;
    connection.pragma_update(None, "query_only", "ON")?;
    connection.authorizer(Some(|context: AuthContext<'_>| {
        let allowed = match context.action {
            AuthAction::Read { .. }
            | AuthAction::Select
            | AuthAction::Recursive
            | AuthAction::Transaction { .. } => true,
            AuthAction::Function { function_name } => {
                !function_name.eq_ignore_ascii_case("load_extension")
            }
            _ => false,
        };
        if allowed {
            Authorization::Allow
        } else {
            Authorization::Deny
        }
    }))?;
    Ok(connection)
}

impl ReadPool {
    fn with_capacity(max_connections: usize, profile_lease: Option<Arc<ProfileLease>>) -> Self {
        Self {
            inner: Arc::new(ReadFence {
                max_connections,
                capacity: Arc::new(Semaphore::new(max_connections)),
                active: Mutex::new(0),
                finished: Condvar::new(),
                idle: Mutex::new(IdlePool::new()),
                _profile_lease: profile_lease,
            }),
        }
    }

    /// Construct a pool with a nonzero connection bound (default is four).
    ///
    /// # Errors
    /// Returns invalid configuration for zero or excessive capacity.
    pub fn new(max_connections: usize) -> Result<Self, WorkerError> {
        Self::checked(max_connections, None)
    }

    /// Construct a bounded read pool retaining the profile lock until all pool handles
    /// and active blocking queries are dropped, including canceled query futures.
    ///
    /// # Errors
    /// Returns invalid configuration for zero or excessive capacity.
    pub(crate) fn with_profile_lease(
        max_connections: usize,
        lease: Arc<ProfileLease>,
    ) -> Result<Self, WorkerError> {
        Self::checked(max_connections, Some(lease))
    }

    fn checked(
        max_connections: usize,
        lease: Option<Arc<ProfileLease>>,
    ) -> Result<Self, WorkerError> {
        if max_connections == 0 || max_connections > Semaphore::MAX_PERMITS {
            return Err(WorkerError::InvalidConfiguration);
        }
        Ok(Self::with_capacity(max_connections, lease))
    }

    /// Closes all idle cached read connections for `path` and invalidates any currently active
    /// queries so they drop their connections on completion instead of returning them to the pool.
    /// Call before deleting or rebuilding a SQLite database file.
    pub fn evict_path(&self, path: &Path) {
        let mut idle = self
            .inner
            .idle
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        idle.epoch = idle.epoch.wrapping_add(1);
        if let Some(removed) = idle.connections.remove(path) {
            idle.total = idle.total.saturating_sub(removed.len());
        }
    }

    #[cfg(test)]
    fn idle_count(&self) -> usize {
        self.inner
            .idle
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .total
    }

    /// Run one owned query batch in one query-only read transaction off the runtime.
    /// Callbacks must be finite and return owned data; they cannot retain a connection.
    ///
    /// # Errors
    /// Returns admission closure, SQLite errors, or a panicked blocking callback.
    pub async fn query<T, F>(&self, path: PathBuf, query: F) -> Result<T, WorkerError>
    where
        T: Send + 'static,
        F: FnOnce(&Transaction<'_>) -> rusqlite::Result<T> + Send + 'static,
    {
        let permit = Arc::clone(&self.inner.capacity)
            .acquire_owned()
            .await
            .map_err(|_| WorkerError::AdmissionClosed)?;
        let active_read = {
            let mut active = self
                .inner
                .active
                .lock()
                .unwrap_or_else(std::sync::PoisonError::into_inner);
            if self.inner.capacity.is_closed() {
                return Err(WorkerError::AdmissionClosed);
            }
            *active += 1;
            ActiveRead {
                fence: Arc::clone(&self.inner),
                _permit: permit,
            }
        };
        let fence = Arc::clone(&self.inner);
        tokio::task::spawn_blocking(move || {
            let _active_read = active_read;
            #[cfg(unix)]
            let current_identity = file_identity(&path);
            let (reused, taken_epoch) = {
                let mut idle = fence
                    .idle
                    .lock()
                    .unwrap_or_else(std::sync::PoisonError::into_inner);
                idle.prune_expired(Instant::now());
                let mut popped = 0usize;
                let conn = idle.connections.get_mut(&path).and_then(|list| {
                    while let Some(entry) = list.pop() {
                        popped += 1;
                        #[cfg(unix)]
                        if current_identity != Some(entry.identity) {
                            continue;
                        }
                        return Some(entry.connection);
                    }
                    None
                });
                idle.total = idle.total.saturating_sub(popped);
                if idle.connections.get(&path).is_some_and(Vec::is_empty) {
                    idle.connections.remove(&path);
                }
                (conn, idle.epoch)
            };
            let mut connection = match reused {
                Some(connection) => connection,
                None => open_readonly(&path)?,
            };
            let transaction = connection.transaction()?;
            let result = query(&transaction)?;
            transaction.commit()?;
            #[cfg(unix)]
            let put_identity = current_identity.or_else(|| file_identity(&path));
            if !fence.capacity.is_closed() {
                let mut idle = fence
                    .idle
                    .lock()
                    .unwrap_or_else(std::sync::PoisonError::into_inner);
                if idle.epoch == taken_epoch && !fence.capacity.is_closed() {
                    let per_path_count = idle.connections.get(&path).map_or(0, Vec::len);
                    #[cfg(unix)]
                    let can_pool = per_path_count < fence.max_connections && put_identity.is_some();
                    #[cfg(not(unix))]
                    let can_pool = per_path_count < fence.max_connections;
                    if can_pool {
                        if idle.total >= MAX_TOTAL_IDLE {
                            idle.evict_oldest();
                        }
                        idle.connections
                            .entry(path)
                            .or_default()
                            .push(IdleConnection {
                                connection,
                                last_used: Instant::now(),
                                #[cfg(unix)]
                                identity: put_identity.unwrap_or((0, 0)),
                            });
                        idle.total += 1;
                    }
                }
            }
            Ok::<T, WorkerError>(result)
        })
        .await
        .map_err(|_| WorkerError::CallbackPanicked)?
    }

    /// Reject new reads and drop all idle pooled connections; admitted blocking reads retain
    /// permits until actually finished.
    pub fn stop_admission(&self) {
        let _active = self
            .inner
            .active
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        self.inner.capacity.close();
        let mut idle = self
            .inner
            .idle
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        idle.epoch = idle.epoch.wrapping_add(1);
        idle.connections.clear();
        idle.total = 0;
    }

    /// Stop admission and wait outside the runtime for all blocking reads to close.
    /// Returns false at the deadline if a query is still active. Keep profile ownership
    /// until a later drain returns true; dropping a query future cannot release its fence.
    ///
    /// # Errors
    /// Returns `RuntimeContext` when called inside a Tokio runtime.
    pub fn drain(&self, deadline: Instant) -> Result<bool, WorkerError> {
        if tokio::runtime::Handle::try_current().is_ok() {
            return Err(WorkerError::RuntimeContext);
        }
        self.stop_admission();
        let mut active = self
            .inner
            .active
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        while *active != 0 {
            let now = Instant::now();
            if now >= deadline {
                return Ok(false);
            }
            let (guard, _) = self
                .inner
                .finished
                .wait_timeout(active, deadline.saturating_duration_since(now))
                .unwrap_or_else(std::sync::PoisonError::into_inner);
            active = guard;
        }
        Ok(true)
    }
}

#[cfg(test)]
mod tests;
