//! What the shell does where the system guards the microphone: asking before a call opens one (macOS
//! hands an app it refused silence, so the call would send nothing unknowingly).
//!
//! Owns the microphone's wish while the system answers. Asking is `system_access`', a refusal's notice
//! and its Open System Settings `call_notice`'s and `notice`'s.

use papo_sdk::{AccountId, CallAttemptId};
use rune::Tx;
use uuid::Uuid;

use super::Shell;
use crate::call::{CallNotice, Event};
use crate::system_access::{self, Device};

/// What waits for the system’s answer about the microphone.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum MicWish {
    /// Join `channel` with the microphone on.
    Join { account: AccountId, channel: Uuid },
    /// Rejoin with the previous attempt’s microphone state.
    #[cfg(windows)]
    Retry {
        account: AccountId,
        attempt: CallAttemptId,
    },
    /// Restoring sound also reopens a previously live microphone.
    #[cfg(windows)]
    RestoreSound {
        account: AccountId,
        attempt: CallAttemptId,
    },
    /// Turn the microphone on in call `attempt`.
    TurnOn {
        account: AccountId,
        attempt: CallAttemptId,
    },
}

impl Shell {
    /// The meter and voice recorder have no listening mode.
    #[cfg(windows)]
    pub(super) fn microphone_blocked(&mut self, tx: &mut Tx) {
        use crate::notice::{Fix, Refusal};
        self.refuse(
            Refusal::Call(
                crate::strings::microphone_blocked().to_owned(),
                Some(Fix::SystemSettings(
                    crate::system_settings::Pane::Microphone,
                )),
            ),
            tx,
        );
    }

    #[cfg(windows)]
    pub(super) fn sound_change_allowed(&mut self) -> bool {
        if matches!(
            self.calls.mic_wish,
            Some(MicWish::TurnOn { .. } | MicWish::RestoreSound { .. })
        ) {
            self.calls.mic_wish = None;
        }
        let Some(call) = self.call.active() else {
            return true;
        };
        if call.settings.audio.with_sound(true).mic_muted() || !call.settings.audio.sound_off() {
            return true;
        }
        self.microphone_allows(MicWish::RestoreSound {
            account: call.account,
            attempt: call.attempt,
        })
    }

    /// Whether the wish may go ahead now: it may once the system lets Papo use the microphone. Otherwise
    /// the system is asked (its question the first time, its kept answer after) and the wish goes on
    /// with the answer (`microphone_answered`). One wish waits at a time; a later one replaces it.
    pub(super) fn microphone_allows(&mut self, wish: MicWish) -> bool {
        #[cfg(target_os = "macos")]
        if system_access::access(Device::Microphone) == system_access::Access::Allowed {
            return true;
        }
        if let Some(waiting) = &mut self.calls.mic_wish {
            *waiting = wish;
            return false;
        }
        let Some(sdk) = &self.sdk else {
            // Nothing to ask with: the call opens the microphone as before.
            return true;
        };
        self.calls.mic_wish = Some(wish);
        self.calls.mic_request += 1;
        let request = self.calls.mic_request;
        let updates = sdk.updates();
        sdk.run(move |_client| async move {
            let allowed = system_access::ask(Device::Microphone).await;
            updates.send_tx(move |shell, tx| shell.microphone_answered(request, allowed, tx));
        });
        false
    }

    /// The system answered about the microphone: the waiting wish goes on, without the microphone if it
    /// was refused (a notice says so, with Open System Settings).
    pub(super) fn microphone_answered(&mut self, request: u64, allowed: bool, tx: &mut Tx) -> bool {
        if self.calls.mic_request != request {
            return false;
        }
        let Some(wish) = self.calls.mic_wish.take() else {
            return false;
        };

        match wish {
            MicWish::Join { account, channel } => {
                let still_shown = self
                    .shown_call_channel()
                    .is_some_and(|key| key.account == account && key.channel == channel);
                if !still_shown {
                    return true;
                }
                if !allowed && self.call.join_mic() {
                    self.call_notice(CallNotice::MicrophoneRefused, tx);
                    // Joined listening: the microphone stays off until the system allows it.
                    self.call_press(Event::JoinMicPressed);
                }
                self.join_now(account, channel);
            }
            #[cfg(windows)]
            MicWish::Retry { account, attempt } => {
                if self
                    .call
                    .shown_ending()
                    .is_some_and(|ending| ending.account == account && ending.attempt == attempt)
                {
                    if !allowed {
                        self.call_notice(CallNotice::MicrophoneRefused, tx);
                    }
                    self.call_press(Event::RetryPressed {
                        account,
                        attempt,
                        mic_allowed: allowed,
                    });
                }
            }
            #[cfg(windows)]
            MicWish::RestoreSound { account, attempt } => {
                if let Some(call) = self.call.active()
                    && call.account == account
                    && call.attempt == attempt
                    && call.settings.audio.sound_off()
                {
                    if allowed || call.settings.audio.with_sound(true).mic_muted() {
                        self.call_press(Event::SoundPressed);
                    } else {
                        self.call_press(Event::ListenOnly);
                        self.call_notice(CallNotice::MicrophoneRefused, tx);
                    }
                }
            }
            MicWish::TurnOn { account, attempt } => {
                let still_muted = self.call.active().is_some_and(|active| {
                    active.account == account
                        && active.attempt == attempt
                        && active.settings.audio.mic_muted()
                });
                if still_muted {
                    if allowed {
                        self.call_press(Event::MicPressed);
                    } else {
                        self.call_notice(CallNotice::MicrophoneRefused, tx);
                    }
                }
            }
        }
        true
    }
}
