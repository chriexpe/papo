//! One generation-scoped, retrying history request per query. Fetch owns canonical admission.

use std::{
    collections::BTreeMap,
    sync::{Arc, Weak},
    time::Duration,
};

use papo_api::{HistoryOrder, HistoryQuery};
use tokio::sync::watch;

use super::{
    HistoryError, HistoryHandle, HistoryPage, channel::Channel, message_key::MessageKey,
    ordering::Point,
};
use crate::{ClientError, Generation, generation::Epoch};

type Key = (Option<MessageKey>, bool, usize, Generation);
type Outcome = Result<Arc<HistoryPage>, Arc<HistoryError>>;
pub(super) type Waiters = watch::Sender<Option<Outcome>>;
type Shared = watch::Receiver<Option<Outcome>>;
pub(super) type Requests = std::sync::Mutex<BTreeMap<Key, Weak<Shared>>>;

/// An independent place in a shared history request. Dropping the last guard stops network
/// work and backoff. An admitted model update always finishes its commit and publication.
pub struct HistoryRevalidation {
    handle: HistoryHandle,
    outcome: Option<Arc<Shared>>,
}

impl HistoryRevalidation {
    /// Delivers an authorized page on the client runtime, even for a foreign executor.
    /// Closing or signalling `stop` releases this caller's interest in a pending refresh.
    pub fn on_page(
        mut self,
        mut stop: watch::Receiver<()>,
        apply: impl FnOnce(Arc<HistoryPage>) + Send + 'static,
    ) {
        let client = self.handle.session.client.clone();
        let token = self.handle.session.inner.tasks.token();
        client.inner.runtime.spawn(async move {
            let _token = token;
            tokio::select! {
                biased;
                _ = stop.changed() => {}
                result = self.outcome() => {
                    if let Some(Ok(page)) = result {
                        apply(page);
                    }
                }
            }
        });
    }

    /// Waits for the shared page or failure. Access is checked again before returning a page.
    /// A cancelled wait can resume. Returns `None` after consumption or executor shutdown.
    pub async fn outcome(&mut self) -> Option<Result<Arc<HistoryPage>, Arc<HistoryError>>> {
        let mut rx = self.outcome.as_deref()?.clone();
        let result = rx.wait_for(Option::is_some).await.ok()?.clone()?;
        self.outcome = None;
        Some(result.and_then(|page| {
            self.handle.check(page.generation)?;
            Ok(page)
        }))
    }
}

struct Request {
    channel: Arc<Channel>,
    key: Key,
    shared: Weak<Shared>,
}

impl Drop for Request {
    fn drop(&mut self) {
        let mut requests = self
            .channel
            .revalidations
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        // A new caller can replace an abandoned request before the old worker observes it.
        if requests
            .get(&self.key)
            .is_some_and(|rx| rx.ptr_eq(&self.shared))
        {
            requests.remove(&self.key);
        }
    }
}

const RETRY_DELAYS: [Duration; 2] = [Duration::from_millis(250), Duration::from_millis(1000)];

fn transient(error: &HistoryError) -> bool {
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
    /// Schedules a generation-fenced refresh without waiting for network latency. Identical
    /// concurrent requests share a single retry budget, including the final failure.
    /// Returns `None` for invalid queries or a closed or unreadable channel.
    #[must_use]
    pub fn revalidate(&self, query: &HistoryQuery<'_>) -> Option<HistoryRevalidation> {
        let cursor = query.cursor.map(Point::from);
        let order = query.order;
        let limit = usize::from(query.limit.unwrap_or(30));
        if !(1..=100).contains(&limit) {
            return None;
        }
        let epoch = self.session.inner.epochs.current();
        self.check(epoch.generation).ok()?;
        let key = (
            cursor.as_ref().map(Point::key).transpose().ok()?,
            order == HistoryOrder::Asc,
            limit,
            epoch.generation,
        );
        // Claim synchronously. Even callers whose tasks first run after the last failure
        // must observe that failure instead of restarting the entire retry schedule.
        let mut requests = self
            .channel
            .revalidations
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        // Weak upgrade races atomically with the last waiter dropping. A cancelled
        // request can never acquire a new subscriber while the worker is winding down.
        if let Some(rx) = requests.get(&key).and_then(Weak::upgrade)
            && rx.borrow().is_none()
        {
            return Some(HistoryRevalidation {
                handle: self.clone(),
                outcome: Some(rx),
            });
        }
        let (waiters, rx) = watch::channel(None);
        let rx = Arc::new(rx);
        requests.insert(key, Arc::downgrade(&rx));
        drop(requests);
        let request = Request {
            channel: Arc::clone(&self.channel),
            key,
            shared: Arc::downgrade(&rx),
        };
        let handle = self.clone();
        let token = self.session.inner.tasks.token();
        self.session.client.inner.runtime.spawn(async move {
            let _token = token;
            let result = handle
                .refresh_page(cursor, order, limit, epoch, &waiters)
                .await;
            waiters.send_replace(Some(result.map(Arc::new).map_err(Arc::new)));
            drop(request);
        });
        Some(HistoryRevalidation {
            handle: self.clone(),
            outcome: Some(rx),
        })
    }

    async fn refresh_page(
        &self,
        cursor: Option<Point>,
        order: HistoryOrder,
        limit: usize,
        epoch: Epoch,
        waiters: &Waiters,
    ) -> Result<HistoryPage, HistoryError> {
        let mut delays = RETRY_DELAYS.into_iter();
        loop {
            let result = self
                .page_current(
                    cursor.clone(),
                    order,
                    limit,
                    epoch.generation,
                    super::channel::PageMode::Revalidate(waiters),
                )
                .await;
            let Err(error) = result else { return result };
            let Some(delay) = delays.next().filter(|_| transient(&error)) else {
                return Err(error);
            };
            tokio::select! {
                biased;
                () = waiters.closed() => return Err(ClientError::Superseded.into()),
                () = self.session.inner.root.cancelled() => return Err(self.account_closed()),
                () = epoch.cancel.cancelled() => return Err(ClientError::Superseded.into()),
                () = tokio::time::sleep(delay) => {}
            }
        }
    }
}
