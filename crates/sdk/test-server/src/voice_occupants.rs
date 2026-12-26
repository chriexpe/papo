//! The others in `TestServer`'s voice rooms, whom a test seats and lets talk.

use serde_json::json;

use crate::{TestServer, voice::VoicePeer};

impl TestServer {
    /// Seeds a remote occupant in a voice channel (visible in `presence_sync.user_voice` and `voice_joined`).
    pub async fn seed_voice_occupant(
        &self,
        channel_id: &str,
        user_id: &str,
        muted: bool,
        camera_on: bool,
        screen_sharing: bool,
    ) {
        let mut state = self.state.lock().await;
        let peer_id = state.voice.next_peer_id();
        let room = state.voice.rooms.entry(channel_id.to_owned()).or_default();
        room.peers.insert(
            user_id.to_owned(),
            VoicePeer {
                peer_id,
                user_id: user_id.to_owned(),
                client_id: format!("seeded-{user_id}"),
                muted,
                camera_on,
                screen_sharing,
                audio_revision: 0,
                routes_revision: 0,
                video_slots: vec![None; 6],
            },
        );
    }

    /// Tells everybody who listens what an occupant does in the channel, as after they joined or
    /// turned something on. Nothing happens for somebody who is not there.
    pub async fn announce_voice_occupant(&self, channel_id: &str, user_id: &str) {
        let state = self.state.lock().await;
        let room = state.voice.rooms.get(channel_id);
        let Some(peer) = room.and_then(|room| room.peers.get(user_id)) else {
            return;
        };
        state.presence.emit(
            None,
            json!({
                "type": "voice_state_update",
                "channel_id": channel_id,
                "user_id": user_id,
                "muted": peer.muted,
                "camera_on": peer.camera_on,
                "screen_sharing": peer.screen_sharing,
                "screen_audio": false,
            }),
        );
    }

    /// Broadcasts `active_speaker_update` for `channel_id` to connected sockets.
    pub async fn emit_active_speakers(&self, channel_id: &str, user_ids: &[&str]) {
        let mut state = self.state.lock().await;
        if let Some(room) = state.voice.rooms.get_mut(channel_id) {
            room.active_speakers = user_ids.iter().map(|id| (*id).to_owned()).collect();
        }
        state.presence.emit(
            None,
            json!({
                "type": "active_speaker_update",
                "channel_id": channel_id,
                "user_ids": user_ids,
            }),
        );
    }
}
