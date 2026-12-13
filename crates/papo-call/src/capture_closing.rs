//! A camera capture let go off the engine loop. Closing a device can block (Android's camera
//! waits for the camera service to let it go), so a capture is dropped on the attempt's blocking
//! workers, which still account for it at release. The next open waits until it is gone: a flip
//! of facing or a reopen must not find the old device still open, which many phones refuse.
//! Closings run in order, each after the one before.
//!
//! Owns only that ordering; what is open and when is `camera.rs`'s.

use crate::attempt_workers::AttemptWorkers;
use std::{
    sync::{Arc, Condvar, Mutex, PoisonError},
    time::Duration,
};

/// The longest an open waits for a closing: a device that never reports closed still lets the
/// next one try (and fail as busy) rather than hold the camera off for good.
const LONGEST_WAIT: Duration = Duration::from_secs(5);

/// One capture being let go; cloned into whatever must wait for it.
#[derive(Clone)]
pub(crate) struct Closing(Arc<(Mutex<bool>, Condvar)>);

impl Closing {
    /// Drops `capture` on `workers` once `before` (the previous closing) is done.
    pub(crate) fn start(
        capture: impl Send + 'static,
        before: Option<Closing>,
        workers: &AttemptWorkers,
    ) -> Self {
        let closing = Self(Arc::new((Mutex::new(false), Condvar::new())));
        let done = closing.clone();
        workers.spawn_blocking(move || {
            // Signalled even if the drop unwinds, so no open waits on a closing that failed.
            let _signal = Signal(done);
            if let Some(before) = before {
                before.wait();
            }
            drop(capture);
        });
        closing
    }

    /// Waits, on a blocking worker, until the capture is gone ([`LONGEST_WAIT`] at most).
    pub(crate) fn wait(&self) {
        let (closed, changed) = &*self.0;
        let guard = closed.lock().unwrap_or_else(PoisonError::into_inner);
        let _ = changed
            .wait_timeout_while(guard, LONGEST_WAIT, |closed| !*closed)
            .unwrap_or_else(PoisonError::into_inner);
    }
}

/// Marks its closing done when dropped.
struct Signal(Closing);

impl Drop for Signal {
    fn drop(&mut self) {
        let (closed, changed) = &*(self.0).0;
        *closed.lock().unwrap_or_else(PoisonError::into_inner) = true;
        changed.notify_all();
    }
}

#[cfg(test)]
mod tests {
    //! Closings run in order, and an open waits for the last one.

    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use tokio_util::sync::CancellationToken;

    /// Records when it is dropped, after a pause.
    struct Slow(Arc<Mutex<Vec<&'static str>>>, &'static str);

    impl Drop for Slow {
        fn drop(&mut self) {
            std::thread::sleep(Duration::from_millis(30));
            self.0.lock().unwrap().push(self.1);
        }
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn closings_run_in_order_and_an_open_waits_for_them() {
        let workers = AttemptWorkers::new(CancellationToken::new());
        let order = Arc::new(Mutex::new(Vec::new()));
        let first = Closing::start(Slow(Arc::clone(&order), "first"), None, &workers);
        let second = Closing::start(Slow(Arc::clone(&order), "second"), Some(first), &workers);
        let opened = Arc::new(AtomicUsize::new(0));
        let seen = Arc::clone(&order);
        let counted = Arc::clone(&opened);
        tokio::task::spawn_blocking(move || {
            second.wait();
            counted.store(seen.lock().unwrap().len(), Ordering::SeqCst);
        })
        .await
        .unwrap();
        assert_eq!(*order.lock().unwrap(), ["first", "second"]);
        assert_eq!(opened.load(Ordering::SeqCst), 2, "the open came after both");
    }
}
