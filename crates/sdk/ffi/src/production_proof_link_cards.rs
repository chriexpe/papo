//! Messages with a link on the loopback server, each with the card that a backend makes of the page.
//! The test brings the pictures and `production_proof_card_pages` what the pages say. No address in
//! them is ever asked: every byte comes from this server, as from a backend.

use base64::{Engine, engine::general_purpose::STANDARD as BASE64};
use papo_sdk_ui::sdk;
use papo_test_server::{TestServer, VIDEO_MP4};

use crate::{
    error::FfiError,
    identity::parse_uuid,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_card_pages::{FfiProofLinkCard, embed},
    production_proof_pictures::{FfiProofPicture, attachment_id, serve},
    production_proof_seed::publish_all,
};

/// As many as a backend keeps of one page.
const MAX_CARD_PICTURES: usize = 8;

#[uniffi::export]
impl FfiProductionProof {
    /// Lets a member send the link of a made-up page of this kind, with its card, and returns the
    /// message's ID. A post shows all `pictures`, any other page the first one, which is also the
    /// first picture of its video. `face` is the encoded PNG of the site's icon and of the author's
    /// picture.
    ///
    /// # Errors
    /// Rejects an unknown channel and more than 8 pictures; preserves fixture closure, task failure
    /// and exhausted fixture identity/time space.
    pub async fn publish_link_card(
        &self,
        server: FfiProofServer,
        channel: u32,
        card: FfiProofLinkCard,
        pictures: Vec<FfiProofPicture>,
        face: Vec<u8>,
    ) -> Result<String, FfiError> {
        if pictures.len() > MAX_CARD_PICTURES {
            return Err(FfiError::InvalidInput);
        }
        let mut messages = self.seed(server).publish(channel, 1)?;
        let message = messages.first_mut().ok_or(FfiError::InvalidInput)?;
        let id = message.id.clone().ok_or(FfiError::InvalidInput)?;
        let message_id = parse_uuid(&id)?;
        let embed_id = attachment_id(message_id, 1);
        let icon_id = attachment_id(message_id, 2);
        let pictures: Vec<_> = pictures
            .into_iter()
            .enumerate()
            .map(|(place, picture)| (attachment_id(message_id, place + 3), picture))
            .collect();
        let embed = embed(card, &embed_id, &icon_id, &pictures);
        message.content.clone_from(&embed.url);
        message.embeds = Some(vec![embed.clone()]);
        self.with_server(server, move |server| async move {
            serve_embed(&server, embed, &pictures, &face).await?;
            serve_picture(&server, &embed_id, &icon_id, face).await?;
            for (picture_id, picture) in pictures {
                serve_picture(&server, &embed_id, &picture_id, picture.bytes).await?;
            }
            serve(
                &server,
                format!("/embeds/{embed_id}/video"),
                VIDEO_MP4.to_vec(),
            )
            .await?;
            publish_all(server, messages).await?;
            Ok(id)
        })
        .await
    }
}

/// The embed as a backend gives it by itself: with its first picture and its author's in it.
async fn serve_embed(
    server: &TestServer,
    embed: sdk::Embed,
    pictures: &[(String, FfiProofPicture)],
    face: &[u8],
) -> Result<(), FfiError> {
    let path = format!("/embeds/{}", embed.id.as_deref().unwrap_or_default());
    let mut answer = serde_json::to_value(embed).map_err(|_| FfiError::InvalidInput)?;
    if let Some((_, first)) = pictures.first() {
        answer["image_data"] = BASE64.encode(&first.bytes).into();
    }
    answer["author_image_data"] = BASE64.encode(face).into();
    let bytes = serde_json::to_vec(&answer).map_err(|_| FfiError::InvalidInput)?;
    serve(server, path, bytes).await
}

async fn serve_picture(
    server: &TestServer,
    embed_id: &str,
    picture_id: &str,
    bytes: Vec<u8>,
) -> Result<(), FfiError> {
    serve(
        server,
        format!("/embeds/{embed_id}/pictures/{picture_id}"),
        bytes,
    )
    .await
}
