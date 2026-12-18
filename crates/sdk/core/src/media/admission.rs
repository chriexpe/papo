//! Coordinate media requests across accounts sharing a server. Only an actual
//! network miss reaches this point. Authorization and deduplication remain
//! scoped to the requesting account and generation in `flights`.

use super::{MediaData, MediaError, MediaService, MediaSource, MediaStream};
use crate::{ClientError, ConnectionState, ServerId, Session, generation::Epoch};
use std::collections::HashMap;
use std::sync::{Arc, Mutex, PoisonError};
use std::time::Duration;
use tokio::sync::Mutex as Queue;
use tokio::time::Instant;

/// Leave capacity for history, socket reconciliation and interactive reads.
/// Avatar misses include negative lookups and launch-time refreshes.
const AVATAR_INTERVAL: Duration = Duration::from_millis(350);
// Allow two pictures together after idle, then replenish three turns per
// second. With the other lanes this averages fewer than eight starts/s.
const PICTURE_INTERVAL: Duration = Duration::from_millis(334);
const ORIGINAL_INTERVAL: Duration = Duration::from_millis(500);
const FALLBACK_COOLDOWN: Duration = Duration::from_secs(2);
/// Bound the effect of untrusted dates on every account using the server.
const MAX_COOLDOWN: Duration = Duration::from_secs(60);
/// A missing gateway must never indefinitely prevent an otherwise usable REST read.
const SYNC_GRACE: Duration = Duration::from_secs(3);

#[derive(Clone, Default)]
pub(super) struct Admission(Arc<Mutex<HashMap<ServerId, Arc<Server>>>>);

#[derive(Default)]
pub(super) struct Server {
    avatars: Queue<Option<Instant>>,
    pictures: Queue<Option<Instant>>,
    attachments: Queue<Option<Instant>>,
    resume: Mutex<Option<Instant>>,
}

impl Admission {
    pub(super) fn server(&self, id: ServerId) -> Arc<Server> {
        let mut servers = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        Arc::clone(servers.entry(id).or_default())
    }
}

impl Server {
    /// Space actual starts, even when all transfer slots were busy. Keep the
    /// FIFO turn only until dispatch. Cancellation consumes no future turn.
    pub(super) async fn admit<T, F, Fut>(
        &self,
        source: &MediaSource,
        mut acquire: F,
    ) -> Result<T, MediaError>
    where
        F: FnMut() -> Fut,
        Fut: Future<Output = Result<T, MediaError>>,
    {
        let lane = match source {
            MediaSource::UserAvatar { .. } | MediaSource::WebhookAvatar { .. } => {
                Some((&self.avatars, AVATAR_INTERVAL, Duration::ZERO))
            }
            MediaSource::Thumbnail(_)
            | MediaSource::EmbedImage { .. }
            | MediaSource::EmbedPicture { .. }
            | MediaSource::EmbedAvatar { .. } => {
                Some((&self.pictures, PICTURE_INTERVAL, PICTURE_INTERVAL))
            }
            // Originals use a separate transfer pool. A full pool must
            // never keep a thumbnail from taking its turn.
            MediaSource::Attachment(_) => {
                Some((&self.attachments, ORIGINAL_INTERVAL, Duration::ZERO))
            }
            _ => None,
        };
        let turn = match lane {
            Some((queue, interval, credit)) => Some((queue.lock().await, interval, credit)),
            None => None,
        };
        loop {
            let earliest = turn
                .as_ref()
                .and_then(|(next, _, credit)| next.and_then(|due| due.checked_sub(*credit)));
            self.wait(earliest).await;
            let permit = acquire().await?;
            // Another account may have received a 429 during acquisition.
            // Yield the slot while the server is cooling down.
            if self.resume_at().is_some_and(|due| due > Instant::now()) {
                continue;
            }
            if let Some((mut next, interval, _)) = turn {
                let now = Instant::now();
                *next = Some(next.unwrap_or(now).max(now) + interval);
            }
            return Ok(permit);
        }
    }

    fn resume_at(&self) -> Option<Instant> {
        *self.resume.lock().unwrap_or_else(PoisonError::into_inner)
    }

    async fn wait(&self, earliest: Option<Instant>) {
        loop {
            let resume = self.resume_at();
            match resume.max(earliest) {
                Some(due) if due > Instant::now() => tokio::time::sleep_until(due).await,
                _ => return,
            }
        }
    }

    fn pause(&self, delay: Duration) {
        let deadline = Instant::now() + delay.min(MAX_COOLDOWN);
        let mut resume = self.resume.lock().unwrap_or_else(PoisonError::into_inner);
        *resume = (*resume).max(Some(deadline));
    }
}

fn cooldown(error: &MediaError) -> Option<Duration> {
    let MediaError::Transport(papo_api::media::MediaError::Api(error)) = error else {
        return None;
    };
    match error {
        papo_api::Error::RateLimited { retry_after } => Some(*retry_after),
        papo_api::Error::Http { status: 429 } | papo_api::Error::Problem { status: 429, .. } => {
            Some(FALLBACK_COOLDOWN)
        }
        _ => None,
    }
}

/// Wait for the account's initial reconciliation to release the server budget.
/// An old request must never resume on a new connection.
pub(super) async fn ready(session: &Session, epoch: &Epoch) -> Result<(), MediaError> {
    let mut connection = session.subscribe_connection();
    let ready = connection.wait_for(|state| {
        state.generation == epoch.generation && state.state == ConnectionState::Online
    });
    tokio::select! {
        biased;
        () = epoch.cancel.cancelled() => Err(ClientError::Superseded.into()),
        result = tokio::time::timeout(SYNC_GRACE, ready) => match result {
            Ok(Err(_)) => Err(ClientError::Closed.into()),
            _ => Ok(()),
        }
    }
}

impl Server {
    /// Retry only an idempotent media GET. All accounts on this server
    /// observe the pause, including video seeks, which otherwise go straight through.
    pub(super) async fn request<T, F, Fut>(&self, epoch: &Epoch, send: F) -> Result<T, MediaError>
    where
        F: FnMut() -> Fut,
        Fut: Future<Output = Result<T, MediaError>>,
    {
        tokio::select! {
            biased;
            () = epoch.cancel.cancelled() => Err(ClientError::Superseded.into()),
            result = self.run(send) => result,
        }
    }

    async fn run<T, F, Fut>(&self, mut send: F) -> Result<T, MediaError>
    where
        F: FnMut() -> Fut,
        Fut: Future<Output = Result<T, MediaError>>,
    {
        let mut retried = false;
        loop {
            self.wait(None).await;
            let result = send().await;
            let Some(delay) = result.as_ref().err().and_then(cooldown) else {
                return result;
            };
            self.pause(delay);
            if retried {
                return result;
            }
            retried = true;
        }
    }
}

impl MediaService {
    /// Read an image for a view that still wants it across a reconnect.
    /// Rejoin under a fresh generation once, on the same account incarnation.
    /// # Errors
    /// As for [`Self::fetch`]. A closed session never switches accounts.
    pub async fn fetch_for_display(
        &self,
        source: MediaSource,
    ) -> Result<crate::Generated<MediaData>, MediaError> {
        self.for_display(|| self.fetch(source.clone())).await
    }

    /// Open a clip for a visible player. Only opening can be repeated on
    /// reconnect. A running stream retains its original authorization.
    /// # Errors
    /// As for [`Self::stream`].
    pub async fn stream_for_display(
        &self,
        source: MediaSource,
    ) -> Result<crate::Generated<MediaStream>, MediaError> {
        self.for_display(|| self.stream(source.clone())).await
    }

    async fn for_display<T, F, Fut>(&self, read: F) -> Result<crate::Generated<T>, MediaError>
    where
        F: Fn() -> Fut,
        Fut: Future<Output = Result<crate::Generated<T>, MediaError>>,
    {
        let result = read().await;
        if let Err(MediaError::Session(reason)) = &result
            && matches!(**reason, ClientError::Superseded)
            && !self.session.is_closed()
        {
            return read().await;
        }
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Uuid;

    impl Server {
        async fn start(&self, source: &MediaSource) {
            self.admit(source, || std::future::ready(Ok(())))
                .await
                .unwrap();
        }
    }

    #[tokio::test(start_paused = true)]
    async fn a_busy_pool_does_not_bunch_the_next_requests_together() {
        let server = Server::default();
        let photo = MediaSource::Thumbnail(Uuid::nil());
        server
            .admit(&photo, || async {
                tokio::time::sleep(Duration::from_secs(1)).await;
                Ok(())
            })
            .await
            .unwrap();
        let sent = Instant::now();
        server.start(&photo).await;
        assert_eq!(sent.elapsed(), Duration::ZERO);
        server.start(&photo).await;
        assert_eq!(sent.elapsed(), PICTURE_INTERVAL);
    }

    #[tokio::test(start_paused = true)]
    async fn avatar_bursts_share_a_server_but_do_not_queue_pictures_or_video() {
        let admission = Admission::default();
        let id = crate::storage_tests::address(1).id();
        let a = admission.server(id);
        let b = admission.server(id);
        let other = admission.server(crate::storage_tests::address(2).id());
        let avatar = MediaSource::UserAvatar { user: Uuid::nil() };
        let photo = MediaSource::Thumbnail(Uuid::nil());
        let start = Instant::now();
        a.start(&avatar).await;
        b.start(&photo).await;
        b.wait(None).await;
        other.start(&avatar).await;
        assert_eq!(start.elapsed(), Duration::ZERO);
        b.start(&avatar).await;
        assert_eq!(start.elapsed(), AVATAR_INTERVAL);
    }

    #[tokio::test(start_paused = true)]
    async fn a_cancelled_picture_does_not_reserve_a_slot() {
        let server = Server::default();
        let photo = MediaSource::Thumbnail(Uuid::nil());
        let start = Instant::now();
        server.start(&photo).await;
        server.start(&photo).await;
        assert!(futures_util::poll!(Box::pin(server.start(&photo))).is_pending());
        server.start(&photo).await;
        assert_eq!(start.elapsed(), PICTURE_INTERVAL);
    }

    #[tokio::test(start_paused = true)]
    async fn a_rate_limit_pauses_queued_work_and_allows_only_one_retry() {
        let server = Server::default();
        let photo = MediaSource::Thumbnail(Uuid::nil());
        server.start(&photo).await;
        let start = Instant::now();
        server.start(&photo).await;
        let mut attempts = 0;
        let refused = |status| {
            MediaError::Transport(papo_api::media::MediaError::Api(papo_api::Error::Http {
                status,
            }))
        };
        let ((), result) = tokio::join!(
            biased;
            server.start(&photo),
            server.run(|| {
                attempts += 1;
                std::future::ready(Err::<(),_>(refused(429)))
            })
        );
        assert!(result.is_err());
        assert_eq!(attempts, 2);
        assert_eq!(start.elapsed(), FALLBACK_COOLDOWN);
        server.wait(None).await;
        assert_eq!(start.elapsed(), FALLBACK_COOLDOWN * 2);
        assert_eq!(cooldown(&refused(404)), None);
    }

    #[tokio::test(start_paused = true)]
    async fn an_idle_picture_lane_refills_only_one_extra_turn() {
        let server = Server::default();
        let photo = MediaSource::Thumbnail(Uuid::nil());
        for _ in 0..2 {
            let start = Instant::now();
            for _ in 0..8 {
                server.start(&photo).await;
            }
            assert_eq!(start.elapsed(), PICTURE_INTERVAL * 6);
            tokio::time::advance(Duration::from_secs(10)).await;
        }
    }

    #[tokio::test(start_paused = true)]
    async fn retry_after_sets_a_shared_deadline_that_a_shorter_pause_cannot_override() {
        let server = Server::default();
        let start = Instant::now();
        let mut attempts = 0;
        let result = server.run(|| {
            attempts += 1;
            std::future::ready(if attempts == 1 {
                Err(MediaError::Transport(papo_api::media::MediaError::Api(
                    papo_api::Error::RateLimited {
                        retry_after: Duration::from_secs(7),
                    },
                )))
            } else {
                Ok(())
            })
        });
        let other = async {
            server.pause(Duration::from_secs(1));
            server
                .start(&MediaSource::UserAvatar { user: Uuid::nil() })
                .await;
            assert_eq!(start.elapsed(), Duration::from_secs(7));
        };
        let (result, ()) = tokio::join!(biased; result, other);
        result.unwrap();
        assert_eq!(attempts, 2);
        assert_eq!(start.elapsed(), Duration::from_secs(7));
        server.pause(Duration::MAX);
        server.wait(None).await;
        assert_eq!(start.elapsed(), Duration::from_secs(7) + MAX_COOLDOWN);
    }
}
