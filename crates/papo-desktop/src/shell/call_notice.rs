//! A call's notices (`docs/design.md` §17.6): "No microphone found. You can listen.", a chosen
//! device the system default stands in for (not there at Join or when chosen, or disconnected
//! during the call), and processing that failed for the call. Each is the notice pill's
//! (§14.1: 4 s, the pointer keeps it, ✕), one gap above the stage's controls in the call's own
//! channel (ending with them, at the stage's right), else one gap above the call pill over the
//! account, else one gap under the floating call pill, which sits at the window's top.
//!
//! Owns the words and the place; when a notice is said is `call`'s (once each time its warning
//! appears), and the pill is `notice`'s.

use papo_sdk::{AudioDeviceKind, FallbackReason};
use rune::{Align, Side, Tx};

use super::Shell;
use crate::call::CallNotice;
use crate::notice::{Fix, Notice, NoticeAt, Refusal};
use crate::strings;

/// What puts `notice` right, where the system has a place for it: the Settings
/// pane that allows what it refused.
fn call_notice_fix(notice: CallNotice) -> Option<Fix> {
    #[cfg(any(windows, target_os = "macos"))]
    {
        use crate::system_settings::Pane;
        let pane = match notice {
            CallNotice::CameraRefused(crate::camera_source::Refusal::Declined) => Pane::Camera,
            CallNotice::MicrophoneRefused => Pane::Microphone,
            #[cfg(target_os = "macos")]
            CallNotice::ShareRefused => Pane::ScreenRecording,
            _ => return None,
        };
        Some(Fix::SystemSettings(pane))
    }
    #[cfg(not(any(windows, target_os = "macos")))]
    {
        let _ = notice;
        None
    }
}

impl Shell {
    /// Says `notice` in the notice pill.
    pub(super) fn call_notice(&mut self, notice: CallNotice, tx: &mut Tx) {
        let Some(words) = self.call_notice_words(notice) else {
            return;
        };
        self.refuse(Refusal::Call(words, call_notice_fix(notice)), tx);
    }

    /// What `notice` says; none for a fallback with no device chosen any more (it was chosen
    /// away since, so there is nothing to name).
    fn call_notice_words(&self, notice: CallNotice) -> Option<String> {
        match notice {
            CallNotice::NoMicrophone => Some(strings::call_no_mic().to_owned()),
            CallNotice::ProcessingOff => Some(strings::call_processing_off().to_owned()),
            CallNotice::SpeechDetectionOff => Some(strings::call_speech_detection_off().to_owned()),
            CallNotice::CameraFailed { busy: true } => Some(strings::call_camera_busy().to_owned()),
            CallNotice::CameraFailed { busy: false } => {
                Some(strings::call_camera_failed().to_owned())
            }
            CallNotice::ShareFailed => Some(strings::call_share_failed().to_owned()),
            CallNotice::ShareUnreachable => Some(strings::call_share_unreachable().to_owned()),
            CallNotice::CameraRefused(refusal) => {
                Some(strings::call_camera_refused(refusal).to_owned())
            }
            #[cfg(any(windows, target_os = "macos"))]
            CallNotice::MicrophoneRefused => Some(strings::call_mic_refused().to_owned()),
            #[cfg(any(windows, target_os = "macos"))]
            CallNotice::ShareRefused => Some(strings::call_share_refused().to_owned()),
            CallNotice::FellBack { device, reason } => {
                let name = self.fallen_back_name(device)?;
                Some(match reason {
                    FallbackReason::Unavailable => strings::call_device_missing(name),
                    FallbackReason::Disconnected => strings::call_device_gone(name),
                })
            }
        }
    }

    /// The name of the device of `kind` chosen for calls, as it was when chosen.
    fn fallen_back_name(&self, kind: AudioDeviceKind) -> Option<&str> {
        self.chosen_device(kind).map(|device| device.name.as_str())
    }

    /// Where `notice` sits.
    pub(super) fn notice_at(&self, notice: &Notice) -> NoticeAt {
        let composer = NoticeAt {
            key: crate::composer::COMPOSER_PILL_KEY,
            side: Side::Top,
            align: Align::Start,
        };
        if !matches!(notice.refusal, Refusal::Call(..)) {
            return composer;
        }
        if self.settings.is_some() {
            return NoticeAt {
                key: crate::settings::SETTINGS_KEY,
                side: Side::Top,
                align: Align::End,
            };
        }
        let on_stage = self.shown_call_channel().is_some_and(|key| {
            self.call.active().is_some_and(|active| {
                active.account == key.account && active.channel == key.channel
            })
        });
        if on_stage {
            // The controls end the stage on the right: the notice ends with them.
            return NoticeAt {
                key: crate::call_stage::CONTROLS_KEY,
                side: Side::Top,
                align: Align::End,
            };
        }
        match self.shown_pill_place() {
            Some(super::call_pill::CardFrom::Account) => NoticeAt {
                key: crate::call_pill::account::ACCOUNT_CALL_KEY,
                side: Side::Top,
                align: Align::Start,
            },
            Some(super::call_pill::CardFrom::Header) => NoticeAt {
                key: crate::call_pill::CALL_PILL_KEY,
                side: Side::Bottom,
                align: Align::Start,
            },
            None => composer,
        }
    }
}
