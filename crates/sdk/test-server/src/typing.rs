//! What everyone hears of a person who types: that they do, in which channel, and their own words
//! for it. Typing is an event and nothing else: the fixture keeps none of it, so a client that
//! connects later is not told, and nothing here ends it by time.

use papo_api::gateway::{KnownEvent, PresenceUpdateEvent, TypingEvent};

use crate::{Error, TestServer, controls::emit, history_controls::emit_channel};

impl TestServer {
    /// Tells everyone who can read the channel that this person types there, or no longer does.
    /// # Errors
    /// Returns [`Error::Configuration`] for a missing channel.
    pub async fn set_typing(
        &self,
        user_id: &str,
        channel_id: &str,
        is_typing: bool,
    ) -> Result<(), Error> {
        let state = self.state.lock().await;
        if !state.resources.holds_messages(channel_id) {
            return Err(Error::Configuration);
        }
        let event = KnownEvent::Typing(Box::new(TypingEvent {
            channel_id: channel_id.into(),
            user_id: user_id.into(),
            is_typing,
        }));
        emit_channel(&state, channel_id, event)
    }

    /// Gives a member words of their own to be shown while they type, and announces them with the
    /// person's presence, which says that they are there.
    /// # Errors
    /// Returns [`Error::Configuration`] for an unknown member.
    pub async fn set_typing_phrase(&self, user_id: &str, phrase: &str) -> Result<(), Error> {
        let mut state = self.state.lock().await;
        let profile = state
            .resources
            .profiles
            .get_mut(user_id)
            .ok_or(Error::Configuration)?;
        profile.typing = phrase.to_owned().into();
        let event = KnownEvent::PresenceUpdate(Box::new(PresenceUpdateEvent {
            user_id: user_id.into(),
            status: "online".into(),
            status_message: profile.status_message.as_deref().map(str::to_owned),
            typing: Some(phrase.into()),
            nickname: profile.nickname.as_deref().map(str::to_owned),
        }));
        emit(&state, None, event)
    }
}
