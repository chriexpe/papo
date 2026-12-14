//! What `ScreenCaptureKit` tells a pick, on threads of its own: the picker's answer (a picked
//! display or window, a close, a failure) and the system stopping a stream (the person stopped
//! sharing from the menu bar, or the window went). Each only sends, or queues work on the main
//! thread (`mac::update`); the session they belong to is `mac`'s.
#![expect(unsafe_code, reason = "Objective-C classes through objc2")]

use std::sync::{Mutex, PoisonError};

use objc2::rc::Retained;
use objc2::runtime::{NSObject, NSObjectProtocol};
use objc2::{AllocAnyThread, DefinedClass, Message, define_class, msg_send};
use objc2_foundation::NSError;
use objc2_screen_capture_kit::{
    SCContentFilter, SCContentSharingPicker, SCContentSharingPickerObserver, SCStream,
    SCStreamDelegate, SCStreamErrorCode,
};
use tokio::sync::oneshot;

use super::mac::{OnMain, update};

/// What the picker answered a pick.
pub(super) enum Answer {
    Picked(OnMain<SCContentFilter>),
    Cancelled,
    /// macOS refused Papo recording the screen.
    Refused,
    Failed,
}

/// Whether `error` is macOS refusing Papo recording the screen.
pub(super) fn refused(error: &NSError) -> bool {
    error.code() == SCStreamErrorCode::UserDeclined.0
}

define_class!(
    /// Hears the picker: its first answer goes to the pick; a later one changes what a running
    /// stream shows (the person changed it from the menu bar).
    #[unsafe(super(NSObject))]
    #[name = "PapoScreenPickerObserver"]
    #[ivars = Mutex<Option<oneshot::Sender<Answer>>>]
    pub(super) struct PickerObserver;

    unsafe impl NSObjectProtocol for PickerObserver {}

    unsafe impl SCContentSharingPickerObserver for PickerObserver {
        #[unsafe(method(contentSharingPicker:didCancelForStream:))]
        fn cancelled(&self, _picker: &SCContentSharingPicker, stream: Option<&SCStream>) {
            // A cancelled change leaves a running stream as it was.
            if stream.is_none() {
                self.answer(Answer::Cancelled);
            }
        }

        #[unsafe(method(contentSharingPicker:didUpdateWithFilter:forStream:))]
        fn updated(
            &self,
            _picker: &SCContentSharingPicker,
            filter: &SCContentFilter,
            stream: Option<&SCStream>,
        ) {
            let filter = OnMain::new(filter.retain());
            match stream {
                Some(stream) => update(OnMain::new(stream.retain()), filter),
                None => self.answer(Answer::Picked(filter)),
            }
        }

        #[unsafe(method(contentSharingPickerStartDidFailWithError:))]
        fn failed(&self, error: &NSError) {
            log::warn!("the screen picker failed: code {}", error.code());
            self.answer(if refused(error) {
                Answer::Refused
            } else {
                Answer::Failed
            });
        }
    }
);

impl PickerObserver {
    pub(super) fn new(answered: oneshot::Sender<Answer>) -> Retained<Self> {
        let this = Self::alloc().set_ivars(Mutex::new(Some(answered)));
        // SAFETY: `NSObject`'s initialiser.
        unsafe { msg_send![super(this), init] }
    }

    /// Sends the pick its answer, once: the picker shared by every pick tells each observer.
    fn answer(&self, answer: Answer) {
        let answered = self
            .ivars()
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .take();
        if let Some(answered) = answered {
            let _ = answered.send(answer);
        }
    }
}

define_class!(
    /// Hears the system stop a stream.
    #[unsafe(super(NSObject))]
    #[name = "PapoScreenStreamDelegate"]
    #[ivars = Mutex<Option<oneshot::Sender<()>>>]
    pub(super) struct StreamDelegate;

    unsafe impl NSObjectProtocol for StreamDelegate {}

    unsafe impl SCStreamDelegate for StreamDelegate {
        #[unsafe(method(stream:didStopWithError:))]
        fn stopped(&self, _stream: &SCStream, error: &NSError) {
            log::info!("the system stopped the shared screen: code {}", error.code());
            let stopped = self
                .ivars()
                .lock()
                .unwrap_or_else(PoisonError::into_inner)
                .take();
            if let Some(stopped) = stopped {
                let _ = stopped.send(());
            }
        }
    }
);

impl StreamDelegate {
    pub(super) fn new(stopped: oneshot::Sender<()>) -> Retained<Self> {
        let this = Self::alloc().set_ivars(Mutex::new(Some(stopped)));
        // SAFETY: `NSObject`'s initialiser.
        unsafe { msg_send![super(this), init] }
    }
}
