//! The voice channel of the loopback server: who sits in it, who talks, and the media that a native
//! image answers its calls with. Without that a call joins and never connects.

use crate::{
    call_native::FfiScreenSource,
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
};
use papo_sdk_ui::sdk;
use papo_test_server::TestServer;
use std::{any::Any, sync::Arc};

/// A screen that nobody captures, for a share whose pictures don't matter.
struct UnseenScreen;

impl sdk::ScreenSource for UnseenScreen {
    fn as_any(&self) -> &(dyn Any + Send + Sync) {
        self
    }
}

/// A screen to share in a call without any device.
#[uniffi::export]
#[must_use]
pub fn proof_screen() -> Arc<FfiScreenSource> {
    FfiScreenSource::from_native(Arc::new(UnseenScreen))
}

#[uniffi::export]
impl FfiProductionProof {
    /// Puts a seeded member into the voice channel, or changes what they do there, and tells
    /// everybody.
    ///
    /// # Errors
    /// Rejects a member that was not seeded; preserves fixture closure and task failure.
    pub async fn seat_in_voice(
        &self,
        server: FfiProofServer,
        member: u32,
        is_muted: bool,
        shows_camera: bool,
        shares_screen: bool,
    ) -> Result<(), FfiError> {
        let user_id = self.member_id(server, member)?;
        let channel_id = self.voice_channel(server);
        self.with_server(server, move |server| async move {
            server
                .seed_voice_occupant(&channel_id, &user_id, is_muted, shows_camera, shares_screen)
                .await;
            server.announce_voice_occupant(&channel_id, &user_id).await;
            Ok(())
        })
        .await
    }

    /// Says that these seeded members talk in the voice channel now, and nobody else.
    ///
    /// # Errors
    /// As [`Self::seat_in_voice`].
    pub async fn talk_in_voice(
        &self,
        server: FfiProofServer,
        members: Vec<u32>,
    ) -> Result<(), FfiError> {
        let channel_id = self.voice_channel(server);
        let users = members
            .into_iter()
            .map(|member| self.member_id(server, member));
        let users = users.collect::<Result<Vec<_>, _>>()?;
        self.with_server(server, move |server| async move {
            let users: Vec<_> = users.iter().map(String::as_str).collect();
            server.emit_active_speakers(&channel_id, &users).await;
            Ok(())
        })
        .await
    }
}

impl FfiProductionProof {
    /// Runs `media`, which answers the calls of `server`, until the proof shuts down.
    ///
    /// # Errors
    /// Returns `Closed` after the proof has shut down.
    pub fn answer_calls_with<F, Fut>(
        &self,
        server: FfiProofServer,
        media: F,
    ) -> Result<(), FfiError>
    where
        F: FnOnce(Arc<TestServer>) -> Fut + Send + 'static,
        Fut: Future<Output = ()> + Send + 'static,
    {
        self.beside_server(server, |server| async move {
            media(server).await;
            Ok(())
        })
        .map(|_| ())
    }
}
