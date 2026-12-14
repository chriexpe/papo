//! What the shell does where macOS guards the microphone: asking before a call opens one (macOS
//! hands an app it refused silence, so the call would send nothing unknowingly).
//!
//! Owns the microphone's wish while macOS answers. Asking is `system_access`', a refusal's notice
//! and its Open System Settings `call_notice`'s and `notice`'s.

use papo_sdk::{AccountId, CallAttemptId};
use rune::Tx;
use uuid::Uuid;

use super::Shell;
use crate::call::{CallNotice, Event};
use crate::system_access::{self, Access, Device};

/// What waits for macOS's answer about the microphone.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum MicWish {
    /// Join `channel` with the microphone on.
    Join { account: AccountId, channel: Uuid },
    /// Turn the microphone on in call `attempt`.
    TurnOn {
        account: AccountId,
        attempt: CallAttemptId,
    },
}

impl Shell {
    /// Whether `wish` may go ahead now: it may once macOS lets Papo use the microphone. Otherwise
    /// macOS is asked (its question the first time, its kept answer after) and the wish goes on
    /// with the answer (`microphone_answered`). One wish waits at a time; a later one replaces it.
    pub(super) fn microphone_allows(&mut self, wish: MicWish) -> bool {
        if system_access::access(Device::Microphone) == Access::Allowed {
            return true;
        }
        let Some(sdk) = &self.sdk else {
            // Nothing to ask with: the call opens the microphone as before.
            return true;
        };
        let asking = self.calls.mic_wish.replace(wish).is_some();
        if !asking {
            let updates = sdk.updates();
            sdk.run(move |_client| async move {
                let allowed = system_access::ask(Device::Microphone).await;
                updates.send_tx(move |shell, tx| shell.microphone_answered(allowed, tx));
            });
        }
        false
    }

    /// macOS answered about the microphone: the waiting wish goes on, without the microphone if it
    /// was refused (a notice says so, with Open System Settings).
    pub(super) fn microphone_answered(&mut self, allowed: bool, tx: &mut Tx) -> bool {
        let Some(wish) = self.calls.mic_wish.take() else {
            return false;
        };
        if !allowed {
            self.call_notice(CallNotice::MicrophoneRefused, tx);
        }
        match wish {
            MicWish::Join { account, channel } => {
                let still_shown = self
                    .shown_call_channel()
                    .is_some_and(|key| key.account == account && key.channel == channel);
                if !still_shown {
                    return true;
                }
                if !allowed && self.call.join_mic() {
                    // Joined listening: the microphone stays off until macOS allows it.
                    self.call_press(Event::JoinMicPressed);
                }
                self.join_now(account, channel);
            }
            MicWish::TurnOn { account, attempt } => {
                let still_muted = self.call.active().is_some_and(|active| {
                    active.account == account
                        && active.attempt == attempt
                        && active.settings.audio.mic_muted()
                });
                if allowed && still_muted {
                    self.call_press(Event::MicPressed);
                }
            }
        }
        true
    }
}
