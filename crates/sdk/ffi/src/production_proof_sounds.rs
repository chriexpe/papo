//! A message with sounds on the loopback server, which brings them: one of each kind that Papo's
//! people send, so that a test can see which of them its device plays.

use papo_sdk_ui::sdk;
use papo_test_server::{SOUND_M4A, SOUND_OGG};

use crate::{
    error::FfiError,
    identity::parse_uuid,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_pictures::{attachment_id, serve},
    production_proof_seed::publish_all,
};

/// Their names, the types that the pinned backend finds for them, and their bytes.
const SOUNDS: [(&str, &str, &[u8]); 2] = [
    ("Song.m4a", "video/mp4", SOUND_M4A),
    ("audio_20261203_141502.ogg", "application/ogg", SOUND_OGG),
];

#[uniffi::export]
impl FfiProductionProof {
    /// Lets a member send an M4A and an Ogg Opus recording, in this order, in one message without
    /// words, and returns the message's ID. As the pinned backend, the server calls neither of them a
    /// sound.
    ///
    /// # Errors
    /// Rejects an unknown channel; preserves fixture closure, task failure and exhausted fixture
    /// identity/time space.
    pub async fn publish_sounds(
        &self,
        server: FfiProofServer,
        channel: u32,
    ) -> Result<String, FfiError> {
        let mut messages = self.seed(server).publish(channel, 1)?;
        let message = messages.first_mut().ok_or(FfiError::InvalidInput)?;
        let message_id = message.id.clone().ok_or(FfiError::InvalidInput)?;
        let id_of_message = parse_uuid(&message_id)?;
        let sounds: Vec<_> = SOUNDS
            .into_iter()
            .enumerate()
            .map(|(place, sound)| (attachment_id(id_of_message, place + 1), sound))
            .collect();
        message.content = Some(String::new());
        message.attachments = Some(
            sounds
                .iter()
                .map(|(id, (name, mime_type, bytes))| sdk::Attachment {
                    id: Some(id.clone()),
                    mime_type: Some((*mime_type).into()),
                    original_file_name: Some((*name).into()),
                    size_bytes: i64::try_from(bytes.len()).ok(),
                    ..sdk::Attachment::default()
                })
                .collect(),
        );
        self.with_server(server, move |server| async move {
            for (id, (_, _, bytes)) in sounds {
                serve(&server, format!("/attachments/{id}"), bytes.to_vec()).await?;
            }
            publish_all(server, messages).await?;
            Ok(message_id)
        })
        .await
    }
}
