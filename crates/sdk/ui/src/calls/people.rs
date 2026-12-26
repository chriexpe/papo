//! Who is in a call or a voice room, as a client shows them: by which name, whose talking ring shows,
//! and what of each is on or off. Yours is as you asked for it, the others' as the server announces
//! it. How long a ring is held is `talkers.rs`'s; how a person is drawn is the client's.

use std::collections::BTreeSet;

use papo_sdk::{LocalAudio, Uuid, VoiceDeviceState};

use super::{ActiveCallView, VoiceRoomView};

#[cfg(test)]
mod tests;

/// One person in a room.
#[derive(Clone, Debug, PartialEq, Eq)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "independent facts of a person (you, talking, camera, sharing), not a mode"
)]
pub struct CallPerson {
    /// Backend user identity.
    pub user: Uuid,
    /// Their nickname, else username, once the account's resources name them.
    pub name: Option<String>,
    /// It is you.
    pub you: bool,
    /// Their talking ring shows. Never on a muted person.
    pub talking: bool,
    /// Whether they can be heard, and hear.
    pub audio: PersonAudio,
    /// Their camera is on (yours: as you asked). Only in the call you are in: outside it nobody's
    /// video shows.
    pub camera: bool,
    /// They share their screen (yours: as you asked, starting or sent). Only in the call you are in.
    pub sharing: bool,
}

/// Whether a person can be heard and hear the call, as far as is known.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PersonAudio {
    /// Their microphone is on, or not known to be off.
    Heard,
    /// Their microphone is off.
    MicOff,
    /// Their sound is off, so their microphone is too: yours only, as the server doesn't carry
    /// anyone else's.
    SoundOff,
}

impl PersonAudio {
    /// Their microphone is off (also while their sound is).
    #[must_use]
    pub fn mic_off(self) -> bool {
        self != Self::Heard
    }

    /// Their sound is off.
    #[must_use]
    pub fn sound_off(self) -> bool {
        self == Self::SoundOff
    }

    /// As the server announces it.
    fn of_device(device: Option<VoiceDeviceState>) -> Self {
        if device.is_some_and(|device| device.muted) {
            Self::MicOff
        } else {
            Self::Heard
        }
    }

    /// As you asked for it.
    fn of_yours(audio: LocalAudio) -> Self {
        if audio.sound_off() {
            Self::SoundOff
        } else if audio.mic_muted() {
            Self::MicOff
        } else {
            Self::Heard
        }
    }
}

impl ActiveCallView {
    /// Who is in the call, you last. The rings of `ringed` show ([`super::Talkers::ringed`]).
    #[must_use]
    pub fn people(&self, ringed: &BTreeSet<Uuid>) -> Vec<CallPerson> {
        let people = self.participants.iter().map(|participant| {
            let you = participant.user == self.account.user();
            let device = participant.device;
            CallPerson {
                user: participant.user,
                name: name(participant.nickname.as_ref(), participant.username.as_ref()),
                you,
                talking: ringed.contains(&participant.user),
                audio: if you {
                    PersonAudio::of_yours(self.settings.audio)
                } else {
                    PersonAudio::of_device(device)
                },
                camera: if you {
                    self.settings.camera_on
                } else {
                    device.is_some_and(|device| device.camera_on)
                },
                sharing: if you {
                    self.screen_share.is_some()
                } else {
                    device.is_some_and(|device| device.screen_sharing)
                },
            }
        });
        you_last(people.collect())
    }
}

impl VoiceRoomView {
    /// Who is in the room as `you` see it, you last. The rings of `ringed` show.
    #[must_use]
    pub fn people(&self, you: Uuid, ringed: &BTreeSet<Uuid>) -> Vec<CallPerson> {
        let people = self.participants.iter().map(|participant| CallPerson {
            user: participant.user,
            name: name(participant.nickname.as_ref(), participant.username.as_ref()),
            you: participant.user == you,
            talking: ringed.contains(&participant.user),
            audio: PersonAudio::of_device(participant.device),
            camera: false,
            sharing: false,
        });
        you_last(people.collect())
    }
}

/// `people` in the order of a list of them: those talking first, then A–Z by name (case aside),
/// anyone without a name before them; ties by ID.
#[must_use]
pub fn in_list_order(mut people: Vec<CallPerson>) -> Vec<CallPerson> {
    people.sort_by_cached_key(|person| {
        (
            !person.talking,
            person.name.as_deref().map(str::to_lowercase),
            person.user,
        )
    });
    people
}

fn name(nickname: Option<&String>, username: Option<&String>) -> Option<String> {
    nickname.or(username).cloned()
}

/// The others keep their order: nobody moves while talking.
fn you_last(mut people: Vec<CallPerson>) -> Vec<CallPerson> {
    people.sort_by_key(|person| person.you);
    people
}
