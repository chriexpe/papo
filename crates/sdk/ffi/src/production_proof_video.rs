//! A message with a video on the loopback server, which brings the video. The SDK asks for its bytes by
//! ranges, as it asks a backend. The same video serves as a file to send: a proof can be opened with
//! an exporter that says what is in it, for hosts without media tools.

use papo_sdk_ui::sdk;
use papo_test_server::{SMALL_VIDEO_MP4, VIDEO_HEIGHT_PX, VIDEO_MP4, VIDEO_WIDTH_PX};
use std::sync::Arc;

use crate::{
    error::FfiError,
    identity::parse_uuid,
    production_proof::{FfiProductionProof, FfiProofConfig, FfiProofServer},
    production_proof_pictures::{attachment_id, serve},
    production_proof_seed::publish_all,
    secret::FfiSecretStore,
};

/// The video's length, in microseconds.
const VIDEO_DURATION_US: u64 = 15_000_000;
/// Its keyframes: one in 25 frames, of which it has five a second.
const VIDEO_KEYFRAMES_US: [u64; 3] = [0, 5_000_000, 10_000_000];

/// The file that [`FfiProductionProof::publish_video`] sends, for one that attaches it.
#[uniffi::export]
#[must_use]
pub fn proof_video() -> Vec<u8> {
    VIDEO_MP4.to_vec()
}

/// The file that a job of the exporter of [`FfiProductionProof::open_with_video_facts`] writes.
#[uniffi::export]
#[must_use]
pub fn proof_small_video() -> Vec<u8> {
    SMALL_VIDEO_MP4.to_vec()
}

#[uniffi::export]
impl FfiProductionProof {
    /// As [`Self::open`], with an exporter that can copy, and encode if `encodes`. It takes every file for
    /// the video that `proof_video` gives, in a container that can be copied or not and with this many
    /// `data_tracks` beside. The first `written` jobs write what `proof_small_video` gives, and
    /// the others fail.
    ///
    /// # Errors
    /// As [`Self::open`].
    #[uniffi::constructor]
    pub fn open_with_video_facts(
        directory: String,
        config: FfiProofConfig,
        store: Arc<dyn FfiSecretStore>,
        copyable: bool,
        encodes: bool,
        data_tracks: u16,
        written: u32,
    ) -> Result<Arc<Self>, FfiError> {
        let container = if copyable {
            sdk::ProbedContainer::Mp4
        } else {
            sdk::ProbedContainer::Other
        };
        let size_bytes = u64::try_from(VIDEO_MP4.len()).map_err(|_| FfiError::InvalidInput)?;
        let mut facts = sdk::MediaFacts::new(container, VIDEO_DURATION_US, size_bytes);
        facts.video = Some(sdk::VideoFacts::new(
            sdk::VideoCoding::H264,
            VIDEO_WIDTH_PX,
            VIDEO_HEIGHT_PX,
        ));
        facts.other_streams = data_tracks;
        facts.keyframes_us = Arc::from(VIDEO_KEYFRAMES_US);
        let exporter = sdk::FakeMediaExporter::new(sdk::ExportCapabilities::new(true, encodes));
        exporter.probe_as(facts);
        for _ in 0..written {
            exporter.then_write(SMALL_VIDEO_MP4.to_vec());
        }
        Self::open_with(directory, config, store, Some(Arc::new(exporter)))
    }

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
