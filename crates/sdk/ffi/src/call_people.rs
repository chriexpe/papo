//! Who is in a call or a room as the shared reading shows them, and what is wrong with a call that
//! goes on. The readings are `papo_sdk_ui`'s, with the rings of the moment they are asked for.
use crate::{
    call_view::{FfiActiveCallView, FfiVoiceRoomView},
    error::FfiError,
    identity::parse_uuid,
    talkers::FfiTalkers,
};
use papo_sdk_ui as ui;
use std::{sync::Arc, time::Instant};

/// Whether a person can be heard and hear the call, as far as is known.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiPersonAudio {
    /// Their microphone is on, or not known to be off.
    Heard,
    /// Their microphone is off.
    MicOff,
    /// Their sound is off, and the microphone with it. Only ever yours.
    SoundOff,
}

impl From<ui::PersonAudio> for FfiPersonAudio {
    fn from(value: ui::PersonAudio) -> Self {
        match value {
            ui::PersonAudio::Heard => Self::Heard,
            ui::PersonAudio::MicOff => Self::MicOff,
            ui::PersonAudio::SoundOff => Self::SoundOff,
        }
    }
}

/// One person in a call or a room.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
#[allow(
    clippy::struct_excessive_bools,
    reason = "independent facts of a person, as the shared record has them"
)]
pub struct FfiCallPerson {
    /// Their UUID.
    pub user_id: String,
    /// Their nickname, else username, once known.
    pub name: Option<String>,
    /// It is the account's own person.
    pub is_you: bool,
    /// Their talking ring shows.
    pub is_talking: bool,
    /// Whether they can be heard, and hear.
    pub audio: FfiPersonAudio,
    /// Their camera is on. Known only of the call that the account is in.
    pub shows_camera: bool,
    /// They share their screen. Known only of the call that the account is in.
    pub shares_screen: bool,
}

impl From<ui::CallPerson> for FfiCallPerson {
    fn from(value: ui::CallPerson) -> Self {
        Self {
            user_id: value.user.to_string(),
            name: value.name,
            is_you: value.you,
            is_talking: value.talking,
            audio: value.audio.into(),
            shows_camera: value.camera,
            shares_screen: value.sharing,
        }
    }
}

/// In which order people come.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiPeopleOrder {
    /// The account's own person last, and nobody moves while talking.
    Steady,
    /// As a list of them: those talking first, then by name.
    Listed,
}

impl FfiPeopleOrder {
    fn of(self, people: Vec<ui::CallPerson>) -> Vec<FfiCallPerson> {
        let people = match self {
            Self::Steady => people,
            Self::Listed => ui::in_list_order(people),
        };
        people.into_iter().map(Into::into).collect()
    }
}

#[uniffi::export]
impl FfiTalkers {
    /// Who is in `active`, with the rings that show now. It must have been observed before.
    #[must_use]
    pub fn people_in_call(
        &self,
        active: &Arc<FfiActiveCallView>,
        order: FfiPeopleOrder,
    ) -> Vec<FfiCallPerson> {
        order.of(active.inner.people(&self.lock().ringed(Instant::now())))
    }

    /// Who is in `room` as the person `you` sees it, with the rings that show now. It must have been
    /// observed before.
    ///
    /// # Errors
    /// Returns `FfiError::InvalidInput` when `you` is not a UUID.
    pub fn people_in_room(
        &self,
        room: &Arc<FfiVoiceRoomView>,
        you: &str,
        order: FfiPeopleOrder,
    ) -> Result<Vec<FfiCallPerson>, FfiError> {
        let you = parse_uuid(you)?;
        Ok(order.of(room.inner.people(you, &self.lock().ringed(Instant::now()))))
    }
}

/// What is wrong with a call under way.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCallTrouble {
    /// Not connected yet.
    Connecting,
    /// Connected, then the connection dropped and is coming back.
    Reconnecting,
    /// Connected, but voice is likely breaking up or lagging.
    Weak,
}

/// What is wrong with `active` now, the strongest first.
#[uniffi::export]
#[must_use]
pub fn call_trouble(active: &Arc<FfiActiveCallView>) -> Option<FfiCallTrouble> {
    ui::CallTrouble::of(&active.inner).map(|trouble| match trouble {
        ui::CallTrouble::Connecting => FfiCallTrouble::Connecting,
        ui::CallTrouble::Reconnecting => FfiCallTrouble::Reconnecting,
        ui::CallTrouble::Weak => FfiCallTrouble::Weak,
    })
}
