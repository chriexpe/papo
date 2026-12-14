//! Windows Graphics Capture. Only the item returned by the system picker
//! can enter a call. The picker belongs to Papo's UI thread. One worker owns
//! the free-threaded pool, D3D context and session until either side stops.
//!
//! The Win32 calls use the active window of the calling UI thread and balance
//! the worker's `WinRT` apartment on that same thread.

#![expect(unsafe_code, reason = "Win32 picker owner and WinRT worker apartment")]

use std::sync::{Arc, mpsc};
use std::time::{Duration, Instant};

use papo_call::HostScreen;
use tokio::sync::oneshot;
use windows::Foundation::TypedEventHandler;
use windows::Graphics::Capture::{
    Direct3D11CaptureFramePool, GraphicsCaptureItem, GraphicsCapturePicker, GraphicsCaptureSession,
};
use windows::Graphics::DirectX::DirectXPixelFormat;
use windows::Win32::Foundation::{E_ABORT, E_ACCESSDENIED, ERROR_CANCELLED};
use windows::Win32::System::WinRT::{RO_INIT_MULTITHREADED, RoInitialize, RoUninitialize};
use windows::Win32::UI::Input::KeyboardAndMouse::GetActiveWindow;
use windows::Win32::UI::Shell::IInitializeWithWindow;
use windows::core::{HRESULT, Interface, Result};

use super::{Picked, Stopping};
use crate::call::control::SharedScreen;

#[path = "win_frames.rs"]
mod frames;

const FORMAT: DirectXPixelFormat = DirectXPixelFormat::B8G8R8A8UIntNormalized;
const BUFFERS: i32 = 2;

fn failure(code: HRESULT) -> Picked {
    if code == E_ACCESSDENIED {
        Picked::Refused
    } else if code == E_ABORT || code == ERROR_CANCELLED.to_hresult() {
        Picked::Cancelled
    } else {
        Picked::Failed
    }
}

pub(super) fn pick(
    mut abandoned: oneshot::Receiver<()>,
) -> impl Future<Output = Picked> + Send + 'static {
    // Start on the UI thread, before returning the future to the SDK.
    let opening = (|| -> Result<_> {
        if !GraphicsCaptureSession::IsSupported()? {
            return Ok(None);
        }
        let picker = GraphicsCapturePicker::new()?;
        let owner: IInitializeWithWindow = picker.cast()?;
        // SAFETY: the active HWND belongs to this thread. Initialize borrows it.
        unsafe {
            let window = GetActiveWindow();
            if window.0.is_null() {
                return Ok(None);
            }
            owner.Initialize(window)?;
        }
        picker.PickSingleItemAsync().map(Some)
    })();
    async move {
        let operation = match opening {
            Ok(Some(operation)) => operation,
            Ok(None) => return Picked::Unreachable,
            Err(error) => return failure(error.code()),
        };
        let item = tokio::select! {
            biased;
            _ = &mut abandoned => {
                let _ = operation.Cancel();
                return Picked::Cancelled;
            }
            result = operation.clone() => match result {
                Ok(item) => item,
                // A dismissed picker completes successfully with a null item.
                Err(error) if error.code().is_ok() => return Picked::Cancelled,
                Err(error) => return failure(error.code()),
            },
        };
        tokio::select! {
            biased;
            _ = abandoned => Picked::Cancelled,
            picked = start(item) => picked,
        }
    }
}

async fn start(item: GraphicsCaptureItem) -> Picked {
    let (ready, answer) = oneshot::channel();
    let worker = std::thread::Builder::new()
        .name("papo-screen-capture".into())
        .spawn(move || {
            // SAFETY: a fresh thread, uninitialized until this call.
            if unsafe { RoInitialize(RO_INIT_MULTITHREADED) }.is_err() {
                return;
            }
            let mut ready = Some(ready);
            if let Err(error) = capture(&item, &mut ready) {
                if let Some(ready) = ready {
                    let _ = ready.send(failure(error.code()));
                }
                log::warn!("Screen capture stopped ({:?})", error.code());
            }
            drop(item);
            // SAFETY: one successful initialization and all capture objects dropped.
            unsafe { RoUninitialize() };
        });
    if worker.is_err() {
        return Picked::Failed;
    }
    answer.await.unwrap_or(Picked::Failed)
}

enum End {
    Released,
    Closed,
}

fn capture(item: &GraphicsCaptureItem, ready: &mut Option<oneshot::Sender<Picked>>) -> Result<()> {
    let mut reader = frames::Reader::new()?;
    let mut size = item.Size()?;
    let mut pool =
        Direct3D11CaptureFramePool::CreateFreeThreaded(&reader.device, FORMAT, BUFFERS, size)?;
    let mut session = pool.CreateCaptureSession(item)?;
    let (stop, ending) = mpsc::channel();
    let closed = stop.clone();
    let token = item.Closed(&TypedEventHandler::new(move |_, _| {
        let _ = closed.send(End::Closed);
        Ok(())
    }))?;
    let result = (|| {
        if ready.as_ref().is_none_or(oneshot::Sender::is_closed) {
            return Ok(());
        }
        session.StartCapture()?;
        let (screen, feed) = HostScreen::frames(move || {
            let _ = stop.send(End::Released);
        });
        let (done, stopped) = oneshot::channel();
        let stopping = Stopping::new(async move { stopped.await.unwrap_or(true) });
        let Some(ready) = ready.take() else {
            return Ok(());
        };
        if ready
            .send(Picked::Screen(SharedScreen(Arc::new(screen)), stopping))
            .is_err()
        {
            return Ok(());
        }
        let mut enlarged = None;
        // The call sends at most 30 fps. No frame waits behind a slow encoder.
        loop {
            match ending.recv_timeout(Duration::from_millis(33)) {
                Ok(end) => {
                    let _ = done.send(matches!(end, End::Closed));
                    return Ok(());
                }
                Err(mpsc::RecvTimeoutError::Disconnected) => return Ok(()),
                Err(mpsc::RecvTimeoutError::Timeout) => {}
            }
            // Recreate can leave a still, enlarged window waiting for
            // another repaint. Request one fresh frame by starting a
            // new session for the same picked item, once per resize.
            if enlarged.is_some_and(|deadline| Instant::now() >= deadline) {
                enlarged = None;
                let fresh = Direct3D11CaptureFramePool::CreateFreeThreaded(
                    &reader.device,
                    FORMAT,
                    BUFFERS,
                    size,
                )?;
                let replacement = fresh.CreateCaptureSession(item)?;
                replacement.StartCapture()?;
                let _ = session.Close();
                let _ = pool.Close();
                session = replacement;
                pool = fresh;
            }
            let frame = match pool.TryGetNextFrame() {
                Ok(frame) => frame,
                Err(error) if error.code().is_ok() => {
                    continue;
                }
                Err(error) => return Err(error),
            };
            let next = frame.ContentSize()?;
            // A still window may never redraw after shrinking. Deliver
            // its last frame before Recreate discards the old pool.
            let complete = reader.push(&frame, &feed)?;
            frame.Close()?;
            if next.Width <= 0 || next.Height <= 0 {
                continue;
            }
            enlarged = refresh_deadline(enlarged, complete, Instant::now());
            if next != size {
                pool.Recreate(&reader.device, FORMAT, BUFFERS, next)?;
                size = next;
            }
        }
    })();
    let _ = item.RemoveClosed(token);
    let _ = session.Close();
    let _ = pool.Close();
    result
}

/// After Recreate, a queued texture from the old pool can still report
/// the new content size. Only a complete copy clears the pending refresh.
/// More clipped frames must not postpone it indefinitely.
fn refresh_deadline(pending: Option<Instant>, complete: bool, now: Instant) -> Option<Instant> {
    if complete {
        None
    } else {
        pending.or_else(|| Some(now + Duration::from_millis(250)))
    }
}

#[cfg(test)]
mod resize_tests {
    use super::*;

    #[test]
    fn another_clipped_texture_after_resize_keeps_the_first_deadline() {
        let now = Instant::now();
        let pending = refresh_deadline(None, false, now);
        assert_eq!(pending, Some(now + Duration::from_millis(250)));
        let later = now + Duration::from_millis(100);
        assert_eq!(refresh_deadline(pending, false, later), pending);
        assert_eq!(refresh_deadline(pending, true, later), None);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dismissing_the_picker_is_not_a_privacy_refusal() {
        assert!(matches!(failure(E_ACCESSDENIED), Picked::Refused));
        assert!(matches!(failure(E_ABORT), Picked::Cancelled));
        assert!(matches!(
            failure(ERROR_CANCELLED.to_hresult()),
            Picked::Cancelled
        ));
        assert!(matches!(
            failure(windows::Win32::Foundation::E_FAIL),
            Picked::Failed
        ));
    }
}
