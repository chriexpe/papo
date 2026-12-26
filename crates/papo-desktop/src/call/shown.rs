//! What a call channel's stage and its rows in the channel list show (`docs/design.md` §17.1,
//! §17.2), read from [`CallState`]: who is in the room, who talks, their marks and cameras,
//! whether you are in, joining or outside, your camera, and what to say. Pure; the drawing is `call_stage`'s and
//! `channel_pane`'s.

use std::sync::Arc;

use papo_sdk::{AccountId, CameraTransmission, LocalAudio, ScreenTransmission, ServerId, Uuid};
use papo_sdk_ui::{ActiveCallView, Talkers, VoiceCapability, in_list_order};
pub(crate) use papo_sdk_ui::{CallPerson as Person, PersonAudio};

use super::pill::Problem;
use super::{CallState, Setback};

/// Whether you share your screen in the call `people` are in.
pub(crate) fn you_share(people: &[Person]) -> bool {
    people.iter().any(|person| person.you && person.sharing)
}

/// A call channel's stage.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum Stage {
    /// You are not in it: who is (nobody: the 64 pt stage), Join if you may, and what to say.
    Outside {
        people: Arc<[Person]>,
        join: Option<JoinControls>,
        setback: Option<Setback>,
    },
    /// A Join on its way, before the call shows: who is there, "Connecting…" and Leave.
    Joining { people: Arc<[Person]> },
    /// You are in it.
    Inside {
        people: Arc<[Person]>,
        /// What is wrong with the call, as the pill says it: Connecting and Reconnecting with
        /// the ring, Weak connection without.
        problem: Option<Problem>,
        /// Your microphone and sound, as you asked for them, and whether push to talk sends now.
        mic: YourMic,
        /// Your camera.
        camera: YourCamera,
        /// Your screen, while you share it: starting (the server hasn't received it yet), sent,
        /// or paused for the connection.
        share: Option<ScreenTransmission>,
    },
}

/// Your microphone in the call you are in, as its controls show it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct YourMic {
    /// Your microphone and sound, as you asked for them.
    pub(crate) audio: LocalAudio,
    /// Push to talk sends it now (its key held, or its release delay running): the button
    /// wears the speaking ring (Christian, 2026-12-02). Never in voice activity, which sends
    /// whenever the microphone is on.
    pub(crate) pushing: bool,
}

impl YourMic {
    /// `active`'s microphone.
    pub(crate) fn of(active: &ActiveCallView) -> YourMic {
        YourMic {
            audio: active.settings.audio,
            pushing: active.settings.input.mode == papo_sdk::InputMode::PushToTalk
                && active.mic_transmission == papo_sdk::MicTransmission::Sending,
        }
    }
}

/// Your camera in the call you are in.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct YourCamera {
    /// You turned it on.
    pub(crate) on: bool,
    /// While on: starting (the server hasn't received it yet), sent, or paused for the
    /// connection. `None` until the engine says, and while off.
    pub(crate) transmission: Option<CameraTransmission>,
}

impl Stage {
    /// Who is on it.
    pub(crate) fn people(&self) -> &[Person] {
        match self {
            Stage::Outside { people, .. }
            | Stage::Joining { people }
            | Stage::Inside { people, .. } => people,
        }
    }

    /// Your share, while you share in the call it shows: how it is sent.
    pub(crate) fn your_share(&self) -> Option<ScreenTransmission> {
        match self {
            Stage::Inside { share, .. } => *share,
            Stage::Outside { .. } | Stage::Joining { .. } => None,
        }
    }

    /// Whether anyone's video shows on it: the video stage rather than the strip.
    pub(crate) fn has_video(&self) -> bool {
        match self {
            Stage::Inside { people, .. } => {
                people.iter().any(|person| person.camera || person.sharing)
            }
            Stage::Outside { .. } | Stage::Joining { .. } => false,
        }
    }
}

/// The controls before Join: how you arrive.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct JoinControls {
    /// The call is joined with the microphone on.
    pub(crate) mic_on: bool,
    /// The call is joined with the camera on.
    pub(crate) camera_on: bool,
}

impl CallState {
    /// `channel`'s stage, as `account` sees it.
    pub(crate) fn stage(&self, account: AccountId, channel: Uuid) -> Stage {
        if let Some(active) = self.active_on(account, channel) {
            return Stage::Inside {
                people: Arc::clone(
                    self.active_people
                        .get_or_init(|| self.people(account, channel).into()),
                ),
                problem: Problem::of(active),
                mic: YourMic::of(active),
                camera: YourCamera {
                    on: active.settings.camera_on,
                    transmission: active.camera_transmission,
                },
                share: active.screen_share,
            };
        }
        let people = self.people(account, channel).into();
        let joining = self
            .joining
            .is_some_and(|joining| joining.account == account && joining.channel == channel);
        if joining {
            return Stage::Joining { people };
        }
        let access = self.access(account, channel);
        let join = (access == VoiceCapability::Allowed).then_some(JoinControls {
            mic_on: self.join_mic,
            camera_on: self.join_camera,
        });
        let setback = if access == VoiceCapability::Denied {
            Some(Setback::CantJoin)
        } else {
            self.setback(account, channel)
        };
        Stage::Outside {
            people,
            join,
            setback,
        }
    }

    /// Who is in `channel`'s room as `account` sees it, others first and you last; the call's
    /// own view while you are in it.
    pub(crate) fn people(&self, account: AccountId, channel: Uuid) -> Vec<Person> {
        if let Some(active) = self.active_on(account, channel) {
            return active.people(&self.talkers.ringed(self.now));
        }
        let Some(room) = self
            .account(account)
            .and_then(|view| view.rooms.get(&channel))
        else {
            return Vec::new();
        };
        let ringed = self
            .room_talkers
            .get(&(account, channel))
            .map(|talkers| talkers.ringed(self.now))
            .unwrap_or_default();
        room.people(account.user(), &ringed)
    }

    /// Who is in `channel`'s room as `account` sees it, in the people list's order
    /// ([`in_list_order`]), or in the order held while the pointer is on a list (newcomers after).
    pub(crate) fn listed(&self, account: AccountId, channel: Uuid) -> Vec<Person> {
        let mut people = in_list_order(self.people(account, channel));
        if let Some(held) = &self.held_order {
            // Stable: those not in the held order keep the list's order, after it.
            people.sort_by_key(|person| {
                held.iter()
                    .position(|user| *user == person.user)
                    .unwrap_or(usize::MAX)
            });
        }
        people
    }

    /// How many are in `channel`'s room as `account` sees it (the call's own view while you are
    /// in it): [`CallState::people`]'s length, without building them.
    pub(crate) fn count(&self, account: AccountId, channel: Uuid) -> usize {
        if let Some(active) = self.active_on(account, channel) {
            return active.participants.len();
        }
        self.account(account)
            .and_then(|view| view.rooms.get(&channel))
            .map_or(0, |room| room.participants.len())
    }

    /// Who is ringed now in each room `account` watches without being in it, by channel: what
    /// a ring's hold running out changes under the call channels in the list.
    pub(crate) fn room_rings(&self, account: AccountId) -> Vec<(Uuid, Vec<Uuid>)> {
        let mut rings: Vec<(Uuid, Vec<Uuid>)> = self
            .room_talkers
            .iter()
            .filter(|((owner, _), _)| *owner == account)
            .map(|((_, channel), talkers)| {
                (*channel, talkers.ringed(self.now).into_iter().collect())
            })
            .collect();
        rings.sort_unstable();
        rings
    }

    /// The server of the call you are in, for its rail tile's disc.
    pub(crate) fn call_server(&self) -> Option<ServerId> {
        self.active().map(|active| active.account.server())
    }

    /// The call under way on `account` and `channel`, if that is where it is.
    /// Who talks in `channel`'s room as `account` sees it, and who arrived when: the call's own
    /// while you are in it, else the room's as watched.
    pub(crate) fn talkers_of(&self, account: AccountId, channel: Uuid) -> Option<&Talkers> {
        if self.active_on(account, channel).is_some() {
            return Some(&self.talkers);
        }
        self.room_talkers.get(&(account, channel))
    }

    fn active_on(&self, account: AccountId, channel: Uuid) -> Option<&ActiveCallView> {
        self.active()
            .filter(|active| active.account == account && active.channel == channel)
    }

    /// What to say on `channel`'s stage after a Join there didn't hold: a refusal before any
    /// call started, else the ending the SDK kept of the client's last call, until put away.
    fn setback(&self, account: AccountId, channel: Uuid) -> Option<Setback> {
        if let Some(refused) = self
            .refused
            .filter(|refused| refused.account == account && refused.channel == channel)
        {
            return Setback::of_refusal(refused.error);
        }
        self.shown_ending()
            .filter(|ending| ending.account == account && ending.channel == channel)
            .and_then(|ending| Setback::of_ending(ending.reason))
    }
}

#[cfg(test)]
#[path = "shown_tests.rs"]
mod tests;
