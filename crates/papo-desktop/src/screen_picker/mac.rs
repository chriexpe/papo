//! `ScreenCaptureKit`'s sharing picker (macOS 14): the system's own window in which the person
//! picks one display or one window, and a capture stream of only that, its frames pushed to the
//! call's screen (`mac_output`). Papo names no source and keeps no choice: each share is picked
//! again.
//!
//! Owns a pick's session from the picker's presenting to its close: answered, cancelled or given
//! up; the stream (sized to what the call sends) started; closed when the call lets go, or when
//! the stream never ran. Hearing the system stop the stream and the picker's answers are
//! `mac_callbacks`'.
//!
//! Every `ScreenCaptureKit` object is made, used and closed on the main thread; the picker's and
//! the stream's callbacks, on threads of their own, only send or queue work there. Nothing off
//! the main thread ever waits for it: a session is closed by queueing its close (`Guard`), even
//! when its pick is dropped half-way (Papo quitting while the picker is open). The picker is the
//! app's one shared picker, so it is active while any session is open (`OPEN_SESSIONS`).
#![expect(
    unsafe_code,
    reason = "ScreenCaptureKit and Grand Central Dispatch calls through objc2"
)]

use std::cell::Cell;
use std::future::Future;
use std::sync::{Arc, Mutex, PoisonError};

use dispatch2::{DispatchQueue, MainThreadBound, run_on_main};
use objc2::rc::Retained;
use objc2::runtime::ProtocolObject;
use objc2::{AllocAnyThread, MainThreadMarker, Message};
use objc2_core_media::{CMTime, CMTimeFlags};
use objc2_core_video::kCVPixelFormatType_32BGRA;
use objc2_foundation::NSError;
use objc2_screen_capture_kit::{
    SCContentFilter, SCContentSharingPicker, SCContentSharingPickerConfiguration,
    SCContentSharingPickerMode, SCStream, SCStreamConfiguration, SCStreamOutputType,
};
use tokio::sync::oneshot;

use super::mac_callbacks::{Answer, PickerObserver, StreamDelegate, refused};
use super::mac_output::FrameOutput;
use super::{Picked, Stopping};
use crate::call::control::SharedScreen;

/// The largest frame asked of the stream, in pixels: what the call sends at most
/// (`papo_call`'s screen capture fits larger ones within it), so the system scales instead.
const LARGEST_PX: (u32, u32) = (1920, 1080);
/// The most frames a second asked of the stream: what the call sends at most.
const FRAMES_PER_SECOND: i32 = 30;
/// Frames the stream may hold before the call takes them.
const QUEUE_DEPTH: isize = 5;

thread_local! {
    /// Sessions open now, on the main thread: the shared picker stays active until the last
    /// closes, so a late close never switches off a newer pick.
    static OPEN_SESSIONS: Cell<usize> = const { Cell::new(0) };
}

/// An Objective-C object made on one thread and carried to the main thread, used only there.
pub(super) struct OnMain<T: Message>(Retained<T>);

impl<T: Message> OnMain<T> {
    pub(super) fn new(object: Retained<T>) -> Self {
        Self(object)
    }

    /// The object, on the main thread. A method, so a closure takes the whole `OnMain`.
    pub(super) fn into_inner(self, _mtm: MainThreadMarker) -> Retained<T> {
        self.0
    }
}

// SAFETY: an `OnMain` is opened only on the main thread, so its object is used from one thread;
// dropped unopened anywhere, it only releases the object, and retain and release are atomic.
unsafe impl<T: Message> Send for OnMain<T> {}

/// A pick's objects, kept and closed on the main thread.
struct Session {
    picker: Retained<SCContentSharingPicker>,
    observer: Retained<PickerObserver>,
    stream: Option<(
        Retained<SCStream>,
        Retained<FrameOutput>,
        Retained<StreamDelegate>,
    )>,
}

impl Session {
    /// Stops the stream, if one runs, and puts the picker away once no other session is open.
    fn close(self) {
        // SAFETY: the session's own stream, output and picker, on the main thread (a `Session`
        // is only opened there).
        unsafe {
            if let Some((stream, output, _delegate)) = &self.stream {
                let _ = stream.removeStreamOutput_type_error(
                    ProtocolObject::from_ref(&**output),
                    SCStreamOutputType::Screen,
                );
                stream.stopCaptureWithCompletionHandler(None);
            }
            self.picker
                .removeObserver(ProtocolObject::from_ref(&*self.observer));
        }
        let open = OPEN_SESSIONS.get().saturating_sub(1);
        OPEN_SESSIONS.set(open);
        if open == 0 {
            // SAFETY: the shared picker, on the main thread.
            unsafe { self.picker.setActive(false) };
        }
    }
}

/// Holds a session from any thread; dropping it queues its close on the main thread, never
/// waiting there (dropping a bare `MainThreadBound` would).
struct Guard(Option<MainThreadBound<Session>>);

impl Guard {
    /// The session, for work on the main thread that closes or keeps it.
    fn take(mut self) -> Option<MainThreadBound<Session>> {
        self.0.take()
    }
}

impl Drop for Guard {
    fn drop(&mut self) {
        if let Some(session) = self.0.take() {
            on_main(move |mtm| session.into_inner(mtm).close());
        }
    }
}

/// Queues `work` on the main thread without waiting for it.
fn on_main(work: impl FnOnce(MainThreadMarker) + Send + 'static) {
    DispatchQueue::main().exec_async(move || run_on_main(work));
}

/// Where a started share's session is, for letting go of the screen.
enum Held {
    /// Not yet stored by the main thread.
    Pending,
    /// The screen was let go of first: the main thread closes the session instead of starting.
    Released,
    /// Stored, its stream started; held only to close it when dropped.
    Running { _guard: Guard },
}

/// Opens the picker; the future answers once the person picked (and the stream started),
/// closed it, or `abandoned` gave it up.
pub(super) fn pick(
    abandoned: oneshot::Receiver<()>,
) -> impl Future<Output = Picked> + Send + 'static {
    let opened = MainThreadMarker::new().map(open);
    if opened.is_none() {
        log::warn!("the screen picker opens only on the main thread");
    }
    async move {
        let Some((guard, answer)) = opened else {
            return Picked::Failed;
        };
        let answer = tokio::select! {
            answer = answer => answer.unwrap_or(Answer::Failed),
            _ = abandoned => Answer::Cancelled,
        };
        // A `Cancelled` or `Failed` answer drops `guard`, which closes the session.
        match answer {
            Answer::Picked(filter) => start(guard, filter).await,
            Answer::Cancelled => Picked::Cancelled,
            Answer::Refused => Picked::Refused,
            Answer::Failed => Picked::Failed,
        }
    }
}

/// Makes the shared picker active for one display or one window and presents it.
fn open(mtm: MainThreadMarker) -> (Guard, oneshot::Receiver<Answer>) {
    let (answered, answer) = oneshot::channel();
    let observer = PickerObserver::new(answered);
    // SAFETY: the shared picker and its configuration, on the main thread.
    let picker = unsafe {
        let picker = SCContentSharingPicker::sharedPicker();
        let configuration = SCContentSharingPickerConfiguration::new();
        configuration.setAllowedPickerModes(
            SCContentSharingPickerMode::SingleDisplay | SCContentSharingPickerMode::SingleWindow,
        );
        picker.setDefaultConfiguration(&configuration);
        picker.addObserver(ProtocolObject::from_ref(&*observer));
        picker.setActive(true);
        picker.present();
        picker
    };
    OPEN_SESSIONS.set(OPEN_SESSIONS.get() + 1);
    let session = Session {
        picker,
        observer,
        stream: None,
    };
    (Guard(Some(MainThreadBound::new(session, mtm))), answer)
}

/// Starts the stream of `filter` on the main thread; the screen once it runs, else `Failed`.
async fn start(guard: Guard, filter: OnMain<SCContentFilter>) -> Picked {
    let (stopped_tx, stopped) = oneshot::channel::<()>();
    let (started_tx, started) = oneshot::channel::<Started>();
    let held = Arc::new(Mutex::new(Held::Pending));
    let (released, let_go) = oneshot::channel::<()>();
    let on_release = Arc::clone(&held);
    let (screen, frames) = papo_call::HostScreen::frames(move || {
        let _ = released.send(());
        let was = std::mem::replace(&mut *lock(&on_release), Held::Released);
        // A running session's guard, dropped here, closes it.
        drop(was);
    });
    let output = OnMain::new(FrameOutput::new(frames));
    let session = guard.take();
    on_main(move |mtm| {
        let Some(session) = session else {
            let _ = started_tx.send(Started::Failed);
            return;
        };
        let mut session = session.into_inner(mtm);
        let mut held = lock(&held);
        if matches!(*held, Held::Released) {
            // Let go of before it started (its pick dropped half-way): nothing starts.
            drop(held);
            session.close();
            let _ = started_tx.send(Started::Failed);
            return;
        }
        let filter = filter.into_inner(mtm);
        session.stream = stream(
            &filter,
            output.into_inner(mtm),
            StreamDelegate::new(stopped_tx),
        );
        let starting = session.stream.as_ref().map(|(stream, ..)| stream.clone());
        // Held before the stream starts, so letting go of the screen from now on closes it.
        *held = Held::Running {
            _guard: Guard(Some(MainThreadBound::new(session, mtm))),
        };
        drop(held);
        match starting {
            Some(stream) => start_capture(&stream, started_tx),
            None => {
                let _ = started_tx.send(Started::Failed);
            }
        }
    });
    // Dropping `screen` when it didn't start lets go of it, which closes the session.
    match started.await.unwrap_or(Started::Failed) {
        Started::Running => {}
        Started::Refused => return Picked::Refused,
        Started::Failed => return Picked::Failed,
    }
    let stopping = Stopping::new(async move {
        tokio::select! {
            stopped = stopped => stopped.is_ok(),
            _ = let_go => false,
        }
    });
    Picked::Screen(SharedScreen(Arc::new(screen)), stopping)
}

fn lock(held: &Mutex<Held>) -> std::sync::MutexGuard<'_, Held> {
    held.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Makes the stream of `filter`, its frames to `output`; `None` when it takes no output.
fn stream(
    filter: &SCContentFilter,
    output: Retained<FrameOutput>,
    delegate: Retained<StreamDelegate>,
) -> Option<(
    Retained<SCStream>,
    Retained<FrameOutput>,
    Retained<StreamDelegate>,
)> {
    let configuration = configuration(filter);
    let queue = DispatchQueue::new("io.github.chriexpe.Papo.screen-frames", None);
    // SAFETY: a stream of the picked filter, its output on a queue of its own, on the main thread.
    let stream = unsafe {
        SCStream::initWithFilter_configuration_delegate(
            SCStream::alloc(),
            filter,
            &configuration,
            Some(ProtocolObject::from_ref(&*delegate)),
        )
    };
    // SAFETY: as above.
    let added = unsafe {
        stream.addStreamOutput_type_sampleHandlerQueue_error(
            ProtocolObject::from_ref(&*output),
            SCStreamOutputType::Screen,
            Some(&queue),
        )
    };
    if let Err(error) = added {
        log::warn!(
            "the shared screen's stream took no output: code {}",
            error.code()
        );
        return None;
    }
    Some((stream, output, delegate))
}

/// How starting a stream ended.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Started {
    Running,
    /// macOS refused Papo recording the screen.
    Refused,
    Failed,
}

/// Starts `stream`, telling `started` how that ended.
fn start_capture(stream: &SCStream, started: oneshot::Sender<Started>) {
    let started = Mutex::new(Some(started));
    let block = block2::RcBlock::new(move |error: *mut NSError| {
        let outcome = if error.is_null() {
            Started::Running
        } else {
            // SAFETY: a non-null error `ScreenCaptureKit` hands over, valid for this call.
            let error = unsafe { &*error };
            log::warn!(
                "the shared screen's stream didn't start: code {}",
                error.code()
            );
            if refused(error) {
                Started::Refused
            } else {
                Started::Failed
            }
        };
        let started = started
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .take();
        if let Some(started) = started {
            let _ = started.send(outcome);
        }
    });
    // SAFETY: starting a stream made on the main thread; Objective-C copies the block.
    unsafe { stream.startCaptureWithCompletionHandler(Some(&block)) };
}

/// Shows `filter` in a running `stream` (the person changed what they share from the menu bar),
/// sized again for it.
pub(super) fn update(stream: OnMain<SCStream>, filter: OnMain<SCContentFilter>) {
    on_main(move |mtm| {
        let stream = stream.into_inner(mtm);
        let filter = filter.into_inner(mtm);
        // SAFETY: the stream the picker named, given the filter it picked for it, on the main
        // thread.
        unsafe {
            stream.updateContentFilter_completionHandler(&filter, None);
            stream.updateConfiguration_completionHandler(&configuration(&filter), None);
        }
    });
}

/// The stream's settings: the picked content at its pixel size, fitted within [`LARGEST_PX`], at
/// most [`FRAMES_PER_SECOND`], BGRA, with the cursor, without sound.
fn configuration(filter: &SCContentFilter) -> Retained<SCStreamConfiguration> {
    // SAFETY: reading the picked filter's size.
    let (rect, scale) = unsafe { (filter.contentRect(), filter.pointPixelScale()) };
    let (width, height) = fitted(
        rect.size.width * f64::from(scale),
        rect.size.height * f64::from(scale),
    );
    // SAFETY: a new configuration, set before it is handed to a stream.
    unsafe {
        let configuration = SCStreamConfiguration::new();
        configuration.setWidth(width);
        configuration.setHeight(height);
        configuration.setMinimumFrameInterval(CMTime {
            value: 1,
            timescale: FRAMES_PER_SECOND,
            flags: CMTimeFlags::Valid,
            epoch: 0,
        });
        configuration.setPixelFormat(kCVPixelFormatType_32BGRA);
        configuration.setShowsCursor(true);
        configuration.setCapturesAudio(false);
        configuration.setQueueDepth(QUEUE_DEPTH);
        configuration
    }
}

/// `width` by `height` pixels fitted within [`LARGEST_PX`], keeping their shape, never scaled
/// up, in even sizes of at least 2; [`LARGEST_PX`] when the size isn't a size.
fn fitted(width: f64, height: f64) -> (usize, usize) {
    let (largest_width, largest_height) = (f64::from(LARGEST_PX.0), f64::from(LARGEST_PX.1));
    if !(width.is_finite() && height.is_finite() && width >= 1.0 && height >= 1.0) {
        return (pixels(largest_width), pixels(largest_height));
    }
    let scale = (largest_width / width)
        .min(largest_height / height)
        .min(1.0);
    let even = |side: f64| (side * scale / 2.0).round().max(1.0) * 2.0;
    (pixels(even(width)), pixels(even(height)))
}

/// A whole number of pixels between 2 and the largest side, as `fitted` makes them.
#[expect(
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    reason = "a whole, positive number no larger than 1920"
)]
fn pixels(side: f64) -> usize {
    side as usize
}

#[cfg(test)]
mod tests {
    use super::fitted;

    #[test]
    fn a_large_screen_is_asked_for_within_what_the_call_sends_keeping_its_shape() {
        assert_eq!(fitted(3840.0, 2160.0), (1920, 1080));
        assert_eq!(fitted(2880.0, 1800.0), (1728, 1080));
        assert_eq!(
            fitted(801.0, 601.0),
            (802, 602),
            "small: its own size, even"
        );
        assert_eq!(fitted(f64::NAN, 10.0), (1920, 1080));
        assert_eq!(fitted(0.0, 10.0), (1920, 1080));
    }
}
