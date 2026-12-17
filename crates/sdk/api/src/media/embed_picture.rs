//! Authenticated whole-image requests for the server's scoped picture relay.

use super::{MediaError, MediaResponse, SMALL_VISUAL_LIMIT_BYTES};
use crate::{Error, RestClient, Uuid, routes};

impl RestClient {
    /// Reads a single gallery picture through its owning embed, without following a site URL.
    ///
    /// # Errors
    /// Returns transport or authorization errors, excessive size, or a partial response.
    pub async fn embed_picture_bytes(
        &self,
        embed: Uuid,
        picture: Uuid,
    ) -> Result<MediaResponse, MediaError> {
        let response = self
            .download_bytes_bounded(
                &routes::GET_EMBEDS_EMBED_ID_PICTURES_PICTURE_ID,
                &[embed.to_string(), picture.to_string()],
                None,
                false,
                SMALL_VISUAL_LIMIT_BYTES,
            )
            .await?;
        if response.status != 200
            || response
                .headers
                .contains_key(reqwest::header::CONTENT_RANGE)
        {
            return Err(Error::Decode.into());
        }
        Ok(response)
    }
}
