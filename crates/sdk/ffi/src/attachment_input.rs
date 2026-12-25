//! Bounded encoded source admission. A provider feeds SDK staging without a second cache file.
//! Reads run only on the SDK's source worker. An unfinished or cancelled producer is an error,
//! never successful EOF; a cooperative reader observes SDK copy/account cancellation.
//!
//! A writer is only woken while `Pipe::state` is free. Waking runs the foreign language's code,
//! which may need a lock that a canceller holds while it waits for `state`: Swift holds a task's
//! own lock while it runs the task's cancellation handler.
use crate::{
    attachments::FfiPendingAttachment, error::FfiError, outgoing_errors::FfiOutgoingError,
    session::FfiSession,
};
use papo_sdk_ui::sdk;
use std::{
    collections::VecDeque,
    io::{self, Read},
    sync::{Arc, Condvar, Mutex},
    time::Duration,
};
use tokio::sync::{OwnedSemaphorePermit, Semaphore};
use tokio_util::sync::CancellationToken;

const MAX_WRITE_BYTES: u32 = 64 * 1024;
const MAX_CHUNK_BYTES: usize = MAX_WRITE_BYTES as usize;
const QUEUED_CHUNKS: usize = 2;
const CANCEL_POLL: Duration = Duration::from_millis(100);

#[derive(Clone, Copy, PartialEq, Eq)]
enum End {
    Open,
    Finished,
    Cancelled,
}
struct Chunk {
    bytes: Vec<u8>,
    _permit: OwnedSemaphorePermit,
}
struct State {
    queue: VecDeque<Chunk>,
    end: End,
}
/// What a reader found.
enum Next {
    Chunk(Vec<u8>),
    End,
    /// Nothing came for `CANCEL_POLL`.
    NotYet,
}
struct Pipe {
    state: Mutex<State>,
    ready: Condvar,
    slots: Arc<Semaphore>,
    cancelled: CancellationToken,
}
impl Pipe {
    fn new() -> Arc<Self> {
        Arc::new(Self {
            state: Mutex::new(State {
                queue: VecDeque::new(),
                end: End::Open,
            }),
            ready: Condvar::new(),
            slots: Arc::new(Semaphore::new(QUEUED_CHUNKS)),
            cancelled: CancellationToken::new(),
        })
    }
    async fn write_chunk(&self, bytes: Vec<u8>) -> Result<(), FfiError> {
        let permit = tokio::select! {
            biased;
            () = self.cancelled.cancelled() => return Err(FfiError::Cancelled),
            permit = Arc::clone(&self.slots).acquire_owned() => permit.map_err(|_| FfiError::Closed)?,
        };
        let mut state = self
            .state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        if state.end != End::Open {
            return Err(FfiError::Closed);
        }
        if !bytes.is_empty() {
            state.queue.push_back(Chunk {
                bytes,
                _permit: permit,
            });
        }
        self.ready.notify_one();
        Ok(())
    }

    fn cancel(&self) {
        let mut state = self
            .state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        // Finish transferred the complete source to SDK staging; the spent producer no
        // longer has authority to interrupt a copy already owned by a message or draft.
        if state.end != End::Open {
            return;
        }
        state.end = End::Cancelled;
        let unread = std::mem::take(&mut state.queue);
        drop(state);
        self.cancelled.cancel();
        drop(unread);
        self.ready.notify_all();
    }

    fn next(&self) -> io::Result<Next> {
        let mut state = self
            .state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        if let Some(chunk) = state.queue.pop_front() {
            drop(state);
            return Ok(Next::Chunk(chunk.bytes));
        }
        match state.end {
            End::Finished => Ok(Next::End),
            End::Cancelled => Err(io::ErrorKind::UnexpectedEof.into()),
            End::Open => {
                drop(
                    self.ready
                        .wait_timeout(state, CANCEL_POLL)
                        .unwrap_or_else(std::sync::PoisonError::into_inner),
                );
                Ok(Next::NotYet)
            }
        }
    }
}
struct Reader {
    pipe: Arc<Pipe>,
    stop: sdk::StagingStop,
    current: Vec<u8>,
    offset: usize,
}
impl Read for Reader {
    fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
        if out.is_empty() {
            return Ok(0);
        }
        loop {
            if self.stop.is_stopped() || self.pipe.cancelled.is_cancelled() {
                return Err(io::ErrorKind::ConnectionAborted.into());
            }
            if self.offset < self.current.len() {
                let count = out.len().min(self.current.len() - self.offset);
                out[..count].copy_from_slice(&self.current[self.offset..self.offset + count]);
                self.offset += count;
                return Ok(count);
            }
            match self.pipe.next()? {
                Next::Chunk(bytes) => {
                    self.current = bytes;
                    self.offset = 0;
                }
                Next::End => return Ok(0),
                Next::NotYet => {}
            }
        }
    }
}
impl Drop for Reader {
    fn drop(&mut self) {
        self.pipe.cancelled.cancel();
        self.pipe.slots.close();
    }
}

/// One sequential input producer. Finish only after a complete provider read; cancel on any
/// source failure or cancelled write. The queue holds at most two 64 KiB encoded chunks.
#[derive(uniffi::Object)]
pub struct FfiAttachmentInput {
    pipe: Arc<Pipe>,
    producer: tokio::sync::Mutex<()>,
    pending: Arc<FfiPendingAttachment>,
}
#[uniffi::export]
impl FfiAttachmentInput {
    /// Captures the SDK pending attachment; it can be admitted before the producer finishes.
    pub fn pending(&self) -> Arc<FfiPendingAttachment> {
        Arc::clone(&self.pending)
    }
    /// The most bytes one `write` takes (64 KiB); a producer sizes its reads by it.
    pub fn max_write_bytes(&self) -> u32 {
        MAX_WRITE_BYTES
    }
    /// Admits one bounded chunk in order. Concurrent producers are rejected.
    /// # Errors
    /// Returns `InvalidInput` beyond `max_write_bytes`, `Busy` for a second producer, or a terminal
    /// cancellation/closure. After cancelling this await, cancel the input before reusing it.
    pub async fn write(&self, bytes: Vec<u8>) -> Result<(), FfiError> {
        if bytes.len() > MAX_CHUNK_BYTES {
            return Err(FfiError::InvalidInput);
        }
        let _one = self.producer.try_lock().map_err(|_| FfiError::Busy)?;
        self.pipe.write_chunk(bytes).await
    }
    /// Marks successful EOF after all admitted chunks. A second finish is a closed capability.
    /// # Errors
    /// Returns `Busy` during another producer operation, `Cancelled` after source failure,
    /// or `Closed` when the input has already finished.
    #[allow(
        clippy::unused_async,
        clippy::unused_async_trait_impl,
        reason = "The ordered foreign producer API remains suspendable for completion, matching write and platform ingestion cleanup."
    )]
    pub async fn finish(&self) -> Result<(), FfiError> {
        let _one = self.producer.try_lock().map_err(|_| FfiError::Busy)?;
        if self.pipe.cancelled.is_cancelled() {
            return Err(FfiError::Cancelled);
        }
        let mut state = self
            .pipe
            .state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        if state.end != End::Open {
            return Err(FfiError::Closed);
        }
        state.end = End::Finished;
        self.pipe.ready.notify_all();
        Ok(())
    }
    /// Interrupts a stalled native source read and rejects further producer writes.
    pub fn cancel(&self) {
        self.pipe.cancel();
    }
}
impl Drop for FfiAttachmentInput {
    fn drop(&mut self) {
        self.pipe.cancel();
    }
}
#[uniffi::export]
impl FfiSession {
    /// Opens one bounded cooperative source on the SDK staging worker.
    /// # Errors
    /// Preserves SDK account admission failures. Source errors arrive on the pending handle.
    pub fn begin_attachment_input(&self) -> Result<Arc<FfiAttachmentInput>, FfiOutgoingError> {
        let pipe = Pipe::new();
        let reading = Arc::clone(&pipe);
        let pending = self
            .inner
            .outgoing()
            .begin_staging_with(move |stop| Reader {
                pipe: reading,
                stop,
                current: Vec::new(),
                offset: 0,
            })?;
        Ok(Arc::new(FfiAttachmentInput {
            pipe,
            producer: tokio::sync::Mutex::new(()),
            pending: FfiPendingAttachment::from_sdk(pending),
        }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        sync::atomic::{AtomicUsize, Ordering},
        task::{Context, Poll, Wake, Waker},
    };

    /// Counts its calls, and those during which `state` could not be locked.
    struct LockProbe {
        pipe: Arc<Pipe>,
        calls: AtomicUsize,
        locked: AtomicUsize,
    }
    impl Wake for LockProbe {
        fn wake(self: Arc<Self>) {
            self.calls.fetch_add(1, Ordering::Relaxed);
            if self.pipe.state.try_lock().is_err() {
                self.locked.fetch_add(1, Ordering::Relaxed);
            }
        }
    }

    /// Lets a third chunk wait for room, and says how `free` woke its writer: how often, and how
    /// often while `state` was locked.
    async fn wakes_of_a_waiting_writer(free: impl FnOnce(&Pipe)) -> (usize, usize) {
        let pipe = Pipe::new();
        for _ in 0..QUEUED_CHUNKS {
            pipe.write_chunk(vec![1]).await.expect("a queued chunk");
        }
        let probe = Arc::new(LockProbe {
            pipe: Arc::clone(&pipe),
            calls: AtomicUsize::new(0),
            locked: AtomicUsize::new(0),
        });
        let waker = Waker::from(Arc::clone(&probe));
        let waiting = pipe.write_chunk(vec![2]);
        tokio::pin!(waiting);
        let polled = waiting.as_mut().poll(&mut Context::from_waker(&waker));
        assert!(polled.is_pending());
        free(&pipe);
        (
            probe.calls.load(Ordering::Relaxed),
            probe.locked.load(Ordering::Relaxed),
        )
    }

    #[tokio::test]
    async fn a_writer_is_never_woken_while_the_state_is_locked() {
        let by_reading = wakes_of_a_waiting_writer(|pipe| {
            assert!(matches!(pipe.next(), Ok(Next::Chunk(_))));
        })
        .await;
        assert_eq!(by_reading, (1, 0));

        let (calls, locked) = wakes_of_a_waiting_writer(Pipe::cancel).await;
        assert!(calls > 0);
        assert_eq!(locked, 0);
    }

    #[tokio::test]
    async fn a_stalled_source_has_bounded_backpressure_and_cancel_wakes_a_writer() {
        let pipe = Pipe::new();
        pipe.write_chunk(vec![1; MAX_CHUNK_BYTES])
            .await
            .expect("first chunk");
        pipe.write_chunk(vec![2; MAX_CHUNK_BYTES])
            .await
            .expect("second chunk");
        let blocked = pipe.write_chunk(vec![3; MAX_CHUNK_BYTES]);
        tokio::pin!(blocked);
        assert!(matches!(futures_util::poll!(&mut blocked), Poll::Pending));
        pipe.cancel();
        assert!(matches!(blocked.await, Err(FfiError::Cancelled)));
        assert!(pipe.state.lock().expect("state").queue.is_empty());
    }
}
