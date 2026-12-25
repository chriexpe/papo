//! Messages with pictures on the loopback server. The test brings the pictures; the SDK asks for them
//! as it asks a backend, first for the small copy and then for the file itself.

use std::collections::BTreeSet;

use papo_sdk_ui::sdk;
use papo_test_server::{EncodedMedia, TestServer};

use crate::{
    error::FfiError,
    identity::parse_uuid,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_seed::{failure, publish_all},
};

const MAX_PICTURES: usize = 10;
const MAX_PICTURE_BYTES: usize = 1024 * 1024;

/// One picture of a message, with what the backend finds out about it.
#[derive(Clone, uniffi::Record)]
pub struct FfiProofPicture {
    /// What the sender called the file.
    pub name: String,
    /// Its media type, such as `image/png`.
    pub mime_type: String,
    /// Width in pixels.
    pub width_px: u32,
    /// Height in pixels.
    pub height_px: u32,
    /// Whether the sender covered it.
    pub spoiler: bool,
    /// The whole encoded file, at most 1 MiB. The server gives the same bytes as its small copy.
    pub bytes: Vec<u8>,
}

#[uniffi::export]
impl FfiProductionProof {
    /// Lets a member send these pictures in one message without words, and returns its ID. As the
    /// pinned backend, the server states the size of the small copy only.
    ///
    /// # Errors
    /// Rejects an unknown channel and anything but 1 to 10 pictures of at most 1 MiB; preserves
    /// fixture closure, task failure and exhausted fixture identity/time space.
    pub async fn publish_pictures(
        &self,
        server: FfiProofServer,
        channel: u32,
        pictures: Vec<FfiProofPicture>,
    ) -> Result<String, FfiError> {
        if pictures.is_empty()
            || pictures.len() > MAX_PICTURES
            || pictures
                .iter()
                .any(|picture| picture.bytes.len() > MAX_PICTURE_BYTES)
        {
            return Err(FfiError::InvalidInput);
        }
        let mut messages = self.seed(server).publish(channel, 1)?;
        let message = messages.first_mut().ok_or(FfiError::InvalidInput)?;
        let id = message.id.clone().ok_or(FfiError::InvalidInput)?;
        let message_id = parse_uuid(&id)?;
        let ids: Vec<String> = (1..=pictures.len())
            .map(|place| attachment_id(message_id, place))
            .collect();
        message.content = Some(String::new());
        message.attachments = Some(
            ids.iter()
                .zip(&pictures)
                .map(|(id, picture)| attachment(id, picture))
                .collect(),
        );
        self.with_server(server, move |server| async move {
            for (id, picture) in ids.into_iter().zip(pictures) {
                for path in [
                    format!("/attachments/{id}"),
                    format!("/attachments/{id}/thumbnail"),
                ] {
                    serve(&server, path, picture.bytes.clone()).await?;
                }
            }
            publish_all(server, messages).await?;
            Ok(id)
        })
        .await
    }
}

/// Lets every account load these bytes at `path`, whole or by ranges.
pub(super) async fn serve(
    server: &TestServer,
    path: String,
    bytes: Vec<u8>,
) -> Result<(), FfiError> {
    server
        .set_encoded_media(EncodedMedia {
            path,
            bytes,
            users: BTreeSet::default(),
            etag: None,
            status: 200,
            content_range: None,
            ranges: true,
        })
        .await
        .map_err(failure)
}

fn attachment(id: &str, picture: &FfiProofPicture) -> sdk::Attachment {
    sdk::Attachment {
        id: Some(id.to_owned()),
        mime_type: Some(picture.mime_type.clone()),
        original_file_name: Some(picture.name.clone()),
        size_bytes: i64::try_from(picture.bytes.len()).ok(),
        thumbnail_id: Some(id.to_owned()),
        thumbnail_width: Some(i64::from(picture.width_px)),
        thumbnail_height: Some(i64::from(picture.height_px)),
        spoiler: Some(picture.spoiler),
        ..sdk::Attachment::default()
    }
}

/// Another ID for each message and each `place` in it, which counts from one.
pub(super) fn attachment_id(message: sdk::Uuid, place: usize) -> String {
    sdk::Uuid::from_u128(message.as_u128() ^ ((place as u128) << 96)).to_string()
}
