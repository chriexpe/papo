//! A message with a video on the loopback server, which brings the video. The SDK asks for its bytes by
//! ranges, as it asks a backend.

use papo_sdk_ui::sdk;
use papo_test_server::{VIDEO_HEIGHT_PX, VIDEO_MP4, VIDEO_WIDTH_PX};

use crate::{
    error::FfiError,
    identity::parse_uuid,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_pictures::{attachment_id, serve},
    production_proof_seed::publish_all,
};

#[uniffi::export]
impl FfiProductionProof {
    /// Lets a member send a video in one message without words, and returns the message's ID. As the
    /// pinned backend, the server states the video's size and has no small copy of it.
    ///
    /// # Errors
    /// Rejects an unknown channel; preserves fixture closure, task failure and exhausted fixture
    /// identity/time space.
    pub async fn publish_video(
        &self,
        server: FfiProofServer,
        channel: u32,
    ) -> Result<String, FfiError> {
        let mut messages = self.seed(server).publish(channel, 1)?;
        let message = messages.first_mut().ok_or(FfiError::InvalidInput)?;
        let message_id = message.id.clone().ok_or(FfiError::InvalidInput)?;
        let id = attachment_id(parse_uuid(&message_id)?, 1);
        message.content = Some(String::new());
        message.attachments = Some(vec![sdk::Attachment {
            id: Some(id.clone()),
            mime_type: Some("video/mp4".into()),
            original_file_name: Some("Video.mp4".into()),
            size_bytes: i64::try_from(VIDEO_MP4.len()).ok(),
            width: Some(i64::from(VIDEO_WIDTH_PX)),
            height: Some(i64::from(VIDEO_HEIGHT_PX)),
            ..sdk::Attachment::default()
        }]);
        self.with_server(server, move |server| async move {
            serve(&server, format!("/attachments/{id}"), VIDEO_MP4.to_vec()).await?;
            publish_all(server, messages).await?;
            Ok(message_id)
        })
        .await
    }
}
