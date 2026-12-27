//! A test's own media in place of the fixture's empty SDP answer: hands over what the callers of
//! the voice rooms send and passes on what the test's media replies. Who is in a room, who may
//! send and which picture is wanted stay in `voice.rs`, `voice_ws.rs` and `voice_ws_slots.rs`.

use serde_json::{Value, json};
use tokio::sync::mpsc;

use crate::{
    TestServer,
    server::State,
    voice::{VoicePeer, VoiceState},
};

/// One caller's stay in a voice room. Whoever joins again is another caller.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct VoiceCaller {
    channel: String,
    user: String,
    client: String,
    peer: String,
}

impl VoiceCaller {
    pub(crate) fn new(channel_id: &str, peer: &VoicePeer) -> Self {
        Self {
            channel: channel_id.to_owned(),
            user: peer.user_id.clone(),
            client: peer.client_id.clone(),
            peer: peer.peer_id.clone(),
        }
    }
}

/// Whose picture is on a track. The same one may be on another track once it was away.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PictureAssignment {
    /// The CSRC its packets need to be let in.
    pub csrc: u32,
    /// User ID of who shows it.
    pub publisher: String,
    /// Their screen, and not their camera.
    pub is_screen: bool,
}

/// What a caller sends to the media of its room. Has no `Debug`: SDP and candidates stay out of
/// logs.
#[non_exhaustive]
pub enum VoiceMediaEvent {
    /// The caller waits for [`TestServer::answer_voice`]. The first offer, or a later one that
    /// changes what the caller sends.
    Offer {
        /// Who offers.
        caller: VoiceCaller,
        /// The offer.
        sdp: String,
    },
    /// Where the caller may be reached.
    Candidate {
        /// Whose address it is.
        caller: VoiceCaller,
        /// The ICE candidate.
        candidate: String,
        /// Index of its SDP media line.
        line: u32,
    },
    /// The caller subscribed to a picture or left one.
    Pictures {
        /// Who watches.
        caller: VoiceCaller,
        /// For the track `papo-video-N` at `N`: none while nobody's picture is on it.
        assignments: Vec<Option<PictureAssignment>>,
    },
    /// The caller left or its socket closed.
    Left {
        /// Who left.
        caller: VoiceCaller,
    },
}

impl VoiceState {
    /// Whether a test's media took `event`.
    pub(crate) fn hand_over(&self, event: VoiceMediaEvent) -> bool {
        self.media
            .as_ref()
            .is_some_and(|media| media.send(event).is_ok())
    }
}

/// Hands over the candidate of a `voice_ice_candidate` command from the caller `user_id`.
pub(crate) fn hand_over_candidate(state: &State, user_id: &str, channel_id: &str, event: &Value) {
    let Some(peer) = state
        .voice
        .rooms
        .get(channel_id)
        .and_then(|room| room.peers.get(user_id))
    else {
        return;
    };
    let line = event.get("sdp_mline_index").and_then(Value::as_u64);
    state.voice.hand_over(VoiceMediaEvent::Candidate {
        caller: VoiceCaller::new(channel_id, peer),
        candidate: text(event, "candidate"),
        // Without one the backend takes the first line.
        line: line.and_then(|line| line.try_into().ok()).unwrap_or(0),
    });
}

/// The string `field` of a command, empty when it has none.
pub(crate) fn text(event: &Value, field: &str) -> String {
    let value = event.get(field).and_then(Value::as_str);
    value.unwrap_or_default().to_owned()
}

impl TestServer {
    /// From now on every voice room's SDP and ICE candidates go to the returned receiver instead of
    /// getting the fixture's empty answer. A later call takes over from an earlier one.
    pub async fn take_over_voice_media(&self) -> mpsc::UnboundedReceiver<VoiceMediaEvent> {
        let (sender, receiver) = mpsc::unbounded_channel();
        self.state.lock().await.voice.media = Some(sender);
        receiver
    }

    /// Answers the offer of `caller` and tells them who is heard: the others in the room, by user
    /// ID, on the tracks `papo-audio-0`, `papo-audio-1` and so on.
    pub async fn answer_voice(&self, caller: &VoiceCaller, sdp: &str) {
        let mut state = self.state.lock().await;
        let state = &mut *state;
        let Some(room) = state.voice.rooms.get_mut(&caller.channel) else {
            return;
        };
        let others = room.peers.keys().filter(|id| **id != caller.user);
        let routes: Vec<Value> = others
            .enumerate()
            .map(|(track, user_id)| {
                json!({"track_id": format!("papo-audio-{track}"), "user_id": user_id, "kind": "audio"})
            })
            .collect();
        let Some(peer) = room.peers.get_mut(&caller.user) else {
            return;
        };
        peer.audio_revision = peer.audio_revision.saturating_add(1);
        state.presence.emit_to_client(
            &caller.client,
            json!({
                "type": "voice_answer",
                "channel_id": caller.channel,
                "peer_id": caller.peer,
                "sdp": sdp,
            }),
        );
        state.presence.emit_to_client(
            &caller.client,
            json!({
                "type": "voice_audio_routes",
                "channel_id": caller.channel,
                "peer_id": caller.peer,
                "revision": peer.audio_revision,
                "routes": routes,
            }),
        );
    }

    /// Tells `caller` where the test's media may be reached; `line` is the SDP media line's index.
    pub async fn send_voice_candidate(&self, caller: &VoiceCaller, candidate: &str, line: u32) {
        self.state.lock().await.presence.emit_to_client(
            &caller.client,
            json!({
                "type": "voice_ice_candidate",
                "channel_id": caller.channel,
                "peer_id": caller.peer,
                "candidate": candidate,
                "sdp_mline_index": line,
            }),
        );
    }
}
