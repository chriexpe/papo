//! Admission of uncached timeline pictures. Disk reads, foreground opens, and
//! chat history bypass this budget. The SDK still bounds concurrent downloads.

use std::sync::Arc;
use std::time::Duration;

use papo_sdk::{ApiError, ApiMediaError, ClientError, MediaError};
use tokio::sync::Mutex;
use tokio::time::Instant;

/// Leave room for chat and other media under the default server request budget.
const START_INTERVAL: Duration = Duration::from_millis(200);
const RATE_COOLDOWN: Duration = Duration::from_secs(2);

#[derive(Clone, Default)]
pub(super) struct Pace {
    turn: Arc<Mutex<()>>,
    next: Arc<Mutex<Option<Instant>>>,
}

impl Pace {
    /// Only the front of the FIFO waits on a timer. Cancellation releases
    /// its turn immediately. A 429 can still extend the deadline while it waits.
    pub(super) async fn admit(&self) {
        let _turn = self.turn.lock().await;
        loop {
            let due = {
                let mut next = self.next.lock().await;
                let now = Instant::now();
                match *next {
                    Some(deadline) if deadline > now => deadline,
                    _ => {
                        *next = Some(now + START_INTERVAL);
                        return;
                    }
                }
            };
            tokio::time::sleep_until(due).await;
        }
    }

    /// A new session can serve the next attempt. A 429 needs a shared pause
    /// even when the caller has exhausted its own retry.
    pub(super) async fn recoverable(&self, error: &MediaError) -> bool {
        match error {
            MediaError::Transport(ApiMediaError::Api(
                ApiError::Http { status: 429 } | ApiError::Problem { status: 429, .. },
            )) => {
                *self.next.lock().await = Some(Instant::now() + RATE_COOLDOWN);
                true
            }
            MediaError::Session(reason) => matches!(**reason, ClientError::Superseded),
            _ => false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test(start_paused = true)]
    async fn cache_misses_are_spaced_and_only_rate_limits_pause_the_queue() {
        let pace = Pace::default();
        let start = Instant::now();
        pace.admit().await;
        assert_eq!(start, Instant::now());
        let refused = MediaError::Transport(ApiMediaError::Api(ApiError::Http { status: 404 }));
        assert!(!pace.recoverable(&refused).await);
        pace.admit().await;
        assert_eq!(start.elapsed(), START_INTERVAL);
        let now = Instant::now();
        let limited = MediaError::Transport(ApiMediaError::Api(ApiError::Http { status: 429 }));
        assert!(pace.recoverable(&limited).await);
        pace.admit().await;
        assert_eq!(now.elapsed(), RATE_COOLDOWN);
        assert!(pace.recoverable(&ClientError::Superseded.into()).await);
    }

    #[tokio::test(start_paused = true)]
    async fn scrolling_away_releases_the_next_slot() {
        let pace = Pace::default();
        pace.admit().await;
        let queued = pace.clone();
        let waiting = tokio::spawn(async move { queued.admit().await });
        tokio::task::yield_now().await;
        waiting.abort();
        let start = Instant::now();
        pace.admit().await;
        assert_eq!(start.elapsed(), START_INTERVAL);
    }
}
