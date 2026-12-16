//! History-handle lifecycle and cache-first admission; fetching and reconnect replay live separately.

use std::{
    collections::BTreeMap,
    sync::{
        Arc,
        atomic::{AtomicUsize, Ordering},
    },
    time::Duration,
};

use papo_api::{HistoryOrder, HistoryQuery, RestClient, Uuid};
use tokio::sync::{Mutex, RwLock, oneshot, watch};

use crate::{AccountCache, ClientError, ConnectionState, Generated, Generation, Session};

use super::{
    HistoryClosedReason, HistoryError, HistoryPage, HistorySource, merge::Ticket, ordering::Point,
    persistence::State, publication::Publication,
};

#[derive(Clone)]
pub(super) struct CacheConnection {
    pub cache: Arc<AccountCache>,
    pub rest: RestClient,
    pub generation: Generation,
}

pub(crate) struct HistoryStore {
    pub(super) changes: watch::Sender<()>,
    pub(crate) counters: Arc<super::diagnostics::Counters>,
    pub(super) access: std::sync::atomic::AtomicU64,
    pub(super) unscoped: Arc<super::unscoped::Journal>,
    pub(super) channels: Mutex<BTreeMap<Uuid, Arc<Channel>>>,
    /// Lock order: `channels` before `admission`.
    pub(crate) admission: RwLock<super::access::Admissions>,
    pub(super) connection: RwLock<Option<CacheConnection>>,
}

impl Default for HistoryStore {
    fn default() -> Self {
        Self {
            counters: Arc::default(),
            access: std::sync::atomic::AtomicU64::new(0),
            unscoped: Arc::default(),
            channels: Mutex::default(),
            admission: RwLock::default(),
            connection: RwLock::default(),
            changes: watch::channel(()).0,
        }
    }
}

impl HistoryStore {
    pub(super) async fn channel(&self, id: Uuid) -> Arc<Channel> {
        let mut channels = self.channels.lock().await;
        self.channel_locked(&mut channels, id)
    }
    pub(super) async fn verified_channel(&self, id: Uuid) -> Result<Arc<Channel>, HistoryError> {
        let mut channels = self.channels.lock().await;
        if let Some(refusal) = self.admission.read().await.refusal(id) {
            return Err(refusal);
        }
        Ok(self.channel_locked(&mut channels, id))
    }
    /// The incarnation live events update: allowed or quarantined, checked atomically with
    /// the lookup so no Arc is created for a channel this session does not admit.
    pub(super) async fn live_channel(&self, id: Uuid) -> Option<Arc<Channel>> {
        let mut channels = self.channels.lock().await;
        let refusal = self.admission.read().await.refusal(id);
        match refusal {
            None | Some(HistoryError::AccessUnknown) => {
                Some(self.channel_locked(&mut channels, id))
            }
            Some(_) => None,
        }
    }

    /// Every incarnation that live events without a channel ID may update.
    pub(super) async fn live_channels(&self) -> Vec<Arc<Channel>> {
        let channels = self.channels.lock().await;
        let admission = self.admission.read().await;
        channels
            .iter()
            .filter(|(id, _)| {
                matches!(
                    admission.refusal(**id),
                    None | Some(HistoryError::AccessUnknown)
                )
            })
            .map(|(_, channel)| Arc::clone(channel))
            .collect()
    }

    /// An existing incarnation, never creating one.
    pub(super) async fn existing(&self, id: Uuid) -> Option<Arc<Channel>> {
        self.channels.lock().await.get(&id).cloned()
    }

    fn channel_locked(
        &self,
        channels: &mut BTreeMap<Uuid, Arc<Channel>>,
        id: Uuid,
    ) -> Arc<Channel> {
        Arc::clone(channels.entry(id).or_insert_with(|| {
            Arc::new(Channel::new(
                id,
                self.changes.clone(),
                Arc::clone(&self.counters),
            ))
        }))
    }
}

type RevalidationKey = (
    Option<super::message_key::MessageKey>,
    bool,
    usize,
    Generation,
);

pub(super) struct Channel {
    pub id: Uuid,
    pub state: Mutex<State>,
    pub opens: AtomicUsize,
    pub pins_serial: Mutex<()>,
    pub last_access: std::sync::atomic::AtomicU64,
    pub(super) publication: std::sync::Mutex<Publication>,
    pub(super) changes: watch::Sender<()>,
    pub(super) revalidations: std::sync::Mutex<BTreeMap<RevalidationKey, watch::Receiver<bool>>>,
}

impl Channel {
    pub fn new(
        id: Uuid,
        changes: watch::Sender<()>,
        counters: Arc<super::diagnostics::Counters>,
    ) -> Self {
        Self {
            id,
            state: Mutex::new(State::with_counters(counters)),
            last_access: std::sync::atomic::AtomicU64::new(0),
            opens: AtomicUsize::new(0),
            pins_serial: Mutex::new(()),
            publication: std::sync::Mutex::default(),
            changes,
            revalidations: std::sync::Mutex::default(),
        }
    }

    pub fn close(&self, reason: HistoryClosedReason) {
        self.publication
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .close(reason);
        self.changes.send_replace(());
    }

    pub fn check(&self) -> Result<(), HistoryError> {
        self.publication
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .check()
    }

    pub fn is_closed(&self) -> bool {
        self.publication
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .is_closed()
    }

    /// Suspend admission and delivery without closing; see `HistoryError::AccessUnknown`.
    pub fn quarantine(&self) {
        self.publication
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .set_quarantined(true);
        self.changes.send_replace(());
    }

    pub fn release(&self) {
        self.publication
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .set_quarantined(false);
        self.changes.send_replace(());
    }
}

/// Revocable raw-history access to one account/channel. Clones share data, not pagination cursors.
/// A caller can independently page from the newest edge or any exact server cursor.
pub struct HistoryHandle {
    pub(super) session: Session,
    pub(super) channel: Arc<Channel>,
}

impl Clone for HistoryHandle {
    fn clone(&self) -> Self {
        self.channel.opens.fetch_add(1, Ordering::Relaxed);
        Self {
            session: self.session.clone(),
            channel: Arc::clone(&self.channel),
        }
    }
}

impl Drop for HistoryHandle {
    fn drop(&mut self) {
        self.channel.opens.fetch_sub(1, Ordering::Relaxed);
        self.channel.changes.send_replace(());
    }
}

/// Guard for an in-flight asynchronous history revalidation.
///
/// Dropping it cancels any pending network fetch or retry backoff, while allowing any
/// already-admitted canonical model mutation and persistence commit to complete coherently.
pub struct HistoryRevalidation {
    cancel: tokio_util::sync::CancellationToken,
    outcome: Option<oneshot::Receiver<Result<HistoryPage, HistoryError>>>,
}

impl HistoryRevalidation {
    /// Awaits the authoritative outcome of this background revalidation so callers can reconcile
    /// initial viewport bounds once refreshed history arrives. Returns `None` if already consumed.
    pub async fn outcome(&mut self) -> Option<Result<HistoryPage, HistoryError>> {
        let receiver = self.outcome.take()?;
        receiver.await.ok()
    }
}

impl Drop for HistoryRevalidation {
    fn drop(&mut self) {
        self.cancel.cancel();
    }
}

struct RevalidationSlot {
    channel: Arc<Channel>,
    key: RevalidationKey,
    done: watch::Sender<bool>,
}

impl Drop for RevalidationSlot {
    fn drop(&mut self) {
        let mut map = self
            .channel
            .revalidations
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        if map
            .get(&self.key)
            .is_some_and(|rx| rx.same_channel(&self.done.subscribe()))
        {
            map.remove(&self.key);
        }
        drop(map);
        let _ = self.done.send(true);
    }
}

const REVALIDATION_RETRY_DELAYS: [Duration; 2] =
    [Duration::from_millis(250), Duration::from_millis(1000)];

fn is_transient_revalidation_error(error: &HistoryError) -> bool {
    matches!(
        error,
        HistoryError::Session(
            ClientError::Timeout
                | ClientError::Api(papo_api::Error::NotDispatched | papo_api::Error::Transport)
        )
    ) || matches!(
        error,
        HistoryError::Session(ClientError::Api(
            papo_api::Error::Problem { status, .. } | papo_api::Error::Http { status }
        )) if *status == 429 || *status >= 500
    )
}

impl HistoryHandle {
    /// The owning account. Account replacement never retargets an existing handle.
    #[must_use]
    pub fn account(&self) -> crate::AccountId {
        self.session.account()
    }

    /// The backend channel UUID.
    #[must_use]
    pub fn channel(&self) -> Uuid {
        self.channel.id
    }

    /// Read a bounded page in either direction, preferring proven cache coverage. Offline
    /// results may be stale and stop at explicit gaps; they never bridge unknown ranges.
    /// `None` with descending order starts at newest; ascending starts at the oldest edge.
    /// # Errors
    /// Returns typed closure, malformed-page, generation, transport or storage failures.
    pub async fn page(&self, query: HistoryQuery<'_>) -> Result<HistoryPage, HistoryError> {
        let cursor = query.cursor.map(Point::from);
        let order = query.order;
        let limit = usize::from(query.limit.unwrap_or(30));
        if limit == 0 || limit > 100 {
            return Err(HistoryError::InvalidPage);
        }
        if let Some(cursor) = &cursor {
            cursor.key()?;
        }
        let handle = self.clone();
        let token = self.session.inner.tasks.token();
        self.session.client.dispatch(async move {
            let _token = token;
            let epoch = handle.session.inner.epochs.current();
            let result = tokio::select! {
                biased;
                () = handle.session.inner.root.cancelled() => Err(handle.account_closed()),
                () = epoch.cancel.cancelled() => Err(HistoryError::from(ClientError::Superseded)),
                result = handle.page_current(cursor, order, limit, epoch.generation) => result,
            };
            Ok(result)
        }).await.map_err(HistoryError::from)?
    }

    /// Reads the canonical cached page for `query` using the history owner's ordered index and
    /// freshness/coverage rules (`O(log N + limit)`), without issuing a network request.
    ///
    /// `HistoryPage::stale` is `true` whenever canonical coverage or payload freshness requires
    /// server revalidation (including partial newest chunks or persisted prior-generation rows).
    /// # Errors
    /// Returns typed closure, invalid-page, generation or storage failures.
    pub async fn cached_page(&self, query: &HistoryQuery<'_>) -> Result<HistoryPage, HistoryError> {
        let cursor = query.cursor.map(Point::from);
        let order = query.order;
        let limit = usize::from(query.limit.unwrap_or(30));
        if limit == 0 || limit > 100 {
            return Err(HistoryError::InvalidPage);
        }
        if let Some(cursor) = &cursor {
            cursor.key()?;
        }
        let handle = self.clone();
        let token = self.session.inner.tasks.token();
        self.session
            .client
            .dispatch(async move {
                let _token = token;
                let epoch = handle.session.inner.epochs.current();
                let result = tokio::select! {
                    biased;
                    () = handle.session.inner.root.cancelled() => Err(handle.account_closed()),
                    () = epoch.cancel.cancelled() => Err(HistoryError::from(ClientError::Superseded)),
                    result = handle.cached_page_current(cursor, order, limit, epoch.generation) => result,
                };
                Ok(result)
            })
            .await
            .map_err(HistoryError::from)?
    }

    /// Schedules an asynchronous, generation-fenced background revalidation of `query` on the
    /// client's runtime without blocking the caller on network latency.
    ///
    /// Identical concurrent revalidations on the same channel are deduplicated, transient
    /// transport/5xx failures perform bounded retries, and cancellation stops pending network work
    /// without interrupting an already-admitted canonical model mutation or persistence commit.
    #[must_use]
    pub fn revalidate(&self, query: &HistoryQuery<'_>) -> Option<HistoryRevalidation> {
        let cursor = query.cursor.map(Point::from);
        let order = query.order;
        let limit = usize::from(query.limit.unwrap_or(30));
        if limit == 0 || limit > 100 {
            return None;
        }
        let cursor_key = match &cursor {
            Some(cursor) => Some(cursor.key().ok()?),
            None => None,
        };
        if self.session.is_closed() || self.channel.check().is_err() {
            return None;
        }
        let cancel = tokio_util::sync::CancellationToken::new();
        let child = cancel.clone();
        let (tx, rx) = oneshot::channel();
        let handle = self.clone();
        let token = self.session.inner.tasks.token();
        self.session.client.inner.runtime.spawn(async move {
            let _token = token;
            let result = handle
                .run_revalidation(cursor, cursor_key, order, limit, child)
                .await;
            if let Err(error) = &result
                && !matches!(
                    error,
                    HistoryError::Session(ClientError::Superseded) | HistoryError::Closed(_)
                )
            {
                log::debug!("history background revalidation failed: {error}");
            }
            let _ = tx.send(result);
        });
        Some(HistoryRevalidation {
            cancel,
            outcome: Some(rx),
        })
    }

    /// Fetches the channel's pin list when online, then reads the pins, newest pin first,
    /// without making detached pins chronological members. A successful fetch also makes
    /// `HistorySnapshot::pins` current for this generation; reconnect refreshes open channels.
    /// # Errors
    /// Returns revoked, unverified, stale-generation or cache failures.
    pub async fn pins(&self) -> Result<Generated<Vec<Arc<papo_api::wire::Message>>>, HistoryError> {
        let handle = self.clone();
        let token = self.session.inner.tasks.token();
        self.session
            .client
            .dispatch(async move {
                let _token = token;
                let epoch = handle.session.inner.epochs.current();
                let work = async {
                    let generation = epoch.generation;
                    let connection = handle.connection().await?;
                    if connection.generation == generation
                        && matches!(
                            handle.session.inner.connection.borrow().state,
                            ConnectionState::Online
                        )
                    {
                        super::fetch::pins(&handle, &connection, generation).await?;
                    }
                    let mut state = handle.channel.state.lock().await;
                    handle.restore(&mut state, &connection, generation).await?;
                    handle.check(generation)?;
                    let value = state
                        .model
                        .pin_order()
                        .iter()
                        .filter_map(|id| state.model.entries.get(id)?.message.clone())
                        .map(Arc::new)
                        .collect();
                    Ok(Generated { generation, value })
                };
                let result = tokio::select! {
                    biased;
                    () = handle.session.inner.root.cancelled() => Err(handle.account_closed()),
                    () = epoch.cancel.cancelled() => Err(HistoryError::from(ClientError::Superseded)),
                    result = work => result,
                };
                Ok(result)
            })
            .await
            .map_err(HistoryError::from)?
    }

    pub(super) fn check(&self, generation: Generation) -> Result<(), HistoryError> {
        self.channel.check()?;
        if self.session.is_closed() {
            return Err(self.account_closed());
        }
        self.session.inner.epochs.validate(generation)?;
        Ok(())
    }

    pub(super) fn account_closed(&self) -> HistoryError {
        self.channel.close(HistoryClosedReason::AccountClosed);
        self.channel
            .check()
            .err()
            .unwrap_or(HistoryError::Closed(HistoryClosedReason::AccountClosed))
    }

    /// Restore and validate this channel's cache incarnation under the caller's state lock.
    /// A revocation that raced the caller is reported as the handle's typed closure, never as
    /// the masked cache row it left behind.
    async fn restore(
        &self,
        state: &mut State,
        connection: &CacheConnection,
        generation: Generation,
    ) -> Result<(), HistoryError> {
        let result = async {
            state
                .ensure(&connection.cache, *self.channel.id.as_bytes(), generation)
                .await?;
            connection
                .cache
                .history_validate(
                    *self.channel.id.as_bytes(),
                    state.set_id.ok_or(HistoryError::Unverified)?,
                    generation,
                )
                .await?;
            self.session
                .inner
                .epochs
                .apply(generation, || self.channel.initialize(state, generation))??;
            Ok(())
        }
        .await;
        result.map_err(|error| self.check(generation).err().unwrap_or(error))
    }

    pub(super) async fn connection(&self) -> Result<CacheConnection, HistoryError> {
        self.channel.check()?;
        self.session
            .inner
            .history
            .connection
            .read()
            .await
            .clone()
            .ok_or(HistoryError::Unverified)
    }

    async fn cached_page_current(
        &self,
        cursor: Option<Point>,
        order: HistoryOrder,
        limit: usize,
        generation: Generation,
    ) -> Result<HistoryPage, HistoryError> {
        self.check(generation)?;
        let connection = self.connection().await?;
        let mut state = self.channel.state.lock().await;
        self.restore(&mut state, &connection, generation).await?;
        self.check(generation)?;
        let cached = state
            .model
            .page(cursor.as_ref(), order, limit, generation.get())?;
        Ok(HistoryPage {
            generation,
            next_cursor: cached
                .messages
                .last()
                .and_then(papo_api::wire::Message::cursor)
                .or_else(|| cached.gap.as_ref().map(|gap| gap.cursor.clone())),
            messages: cached.messages.into_iter().map(Arc::new).collect(),
            source: HistorySource::Cache,
            stale: !cached.fresh,
            has_more: cached.has_more,
            gap: cached.gap,
        })
    }

    async fn run_revalidation(
        &self,
        cursor: Option<Point>,
        cursor_key: Option<super::message_key::MessageKey>,
        order: HistoryOrder,
        limit: usize,
        cancel: tokio_util::sync::CancellationToken,
    ) -> Result<HistoryPage, HistoryError> {
        let epoch = self.session.inner.epochs.current();
        let generation = epoch.generation;
        let key = (cursor_key, order == HistoryOrder::Asc, limit, generation);
        // Deduplicate concurrent identical revalidations on the same channel and generation.
        let slot = loop {
            if cancel.is_cancelled() || epoch.cancel.is_cancelled() {
                return Err(ClientError::Superseded.into());
            }
            if self.session.inner.root.is_cancelled() {
                return Err(self.account_closed());
            }
            let claimed = {
                let mut map = self
                    .channel
                    .revalidations
                    .lock()
                    .unwrap_or_else(std::sync::PoisonError::into_inner);
                if let Some(rx) = map.get(&key) {
                    Err(rx.clone())
                } else {
                    let (done, rx) = watch::channel(false);
                    map.insert(key, rx);
                    Ok(RevalidationSlot {
                        channel: Arc::clone(&self.channel),
                        key,
                        done,
                    })
                }
            };
            match claimed {
                Ok(slot) => break slot,
                Err(mut rx) => {
                    let wait = rx.wait_for(|done| *done);
                    tokio::select! {
                        biased;
                        () = cancel.cancelled() => return Err(ClientError::Superseded.into()),
                        () = self.session.inner.root.cancelled() => return Err(self.account_closed()),
                        () = epoch.cancel.cancelled() => return Err(ClientError::Superseded.into()),
                        _ = wait => {}
                    }
                    let cached = self
                        .cached_page_current(cursor.clone(), order, limit, generation)
                        .await?;
                    if !cached.stale {
                        return Ok(cached);
                    }
                }
            }
        };
        let _slot = slot;
        let mut attempt = 0usize;
        loop {
            match self
                .page_current_cancellable(cursor.clone(), order, limit, generation, Some(&cancel))
                .await
            {
                Ok(page) => return Ok(page),
                Err(error)
                    if attempt < REVALIDATION_RETRY_DELAYS.len()
                        && is_transient_revalidation_error(&error)
                        && !cancel.is_cancelled() =>
                {
                    let delay = REVALIDATION_RETRY_DELAYS[attempt];
                    attempt += 1;
                    tokio::select! {
                        biased;
                        () = cancel.cancelled() => return Err(ClientError::Superseded.into()),
                        () = self.session.inner.root.cancelled() => return Err(self.account_closed()),
                        () = epoch.cancel.cancelled() => return Err(ClientError::Superseded.into()),
                        () = tokio::time::sleep(delay) => {}
                    }
                }
                Err(error) => return Err(error),
            }
        }
    }

    async fn page_current(
        &self,
        cursor: Option<Point>,
        order: HistoryOrder,
        limit: usize,
        generation: Generation,
    ) -> Result<HistoryPage, HistoryError> {
        self.page_current_cancellable(cursor, order, limit, generation, None)
            .await
    }

    async fn page_current_cancellable(
        &self,
        cursor: Option<Point>,
        order: HistoryOrder,
        limit: usize,
        generation: Generation,
        cancel: Option<&tokio_util::sync::CancellationToken>,
    ) -> Result<HistoryPage, HistoryError> {
        if cancel.is_some_and(tokio_util::sync::CancellationToken::is_cancelled) {
            return Err(ClientError::Superseded.into());
        }
        self.check(generation)?;
        let connection = self.connection().await?;
        let ticket = {
            let mut state = self.channel.state.lock().await;
            if cancel.is_some_and(tokio_util::sync::CancellationToken::is_cancelled) {
                return Err(ClientError::Superseded.into());
            }
            self.restore(&mut state, &connection, generation).await?;
            self.check(generation)?;
            let cached = state
                .model
                .page(cursor.as_ref(), order, limit, generation.get())?;
            let online = connection.generation == generation
                && matches!(
                    self.session.inner.connection.borrow().state,
                    ConnectionState::Online
                );
            if !online || cached.fresh {
                return Ok(HistoryPage {
                    generation,
                    next_cursor: cached
                        .messages
                        .last()
                        .and_then(papo_api::wire::Message::cursor)
                        .or_else(|| cached.gap.as_ref().map(|gap| gap.cursor.clone())),
                    messages: cached.messages.into_iter().map(Arc::new).collect(),
                    source: HistorySource::Cache,
                    stale: !cached.fresh,
                    has_more: cached.has_more,
                    gap: cached.gap,
                });
            }
            Ticket {
                channel: *self.channel.id.as_bytes(),
                generation: generation.get(),
                revision: state.model.revision,
                cursor,
                order,
                limit,
            }
        };
        super::fetch::page_cancellable(self, &connection, ticket, cancel).await
    }
}
