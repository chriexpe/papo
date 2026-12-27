//! The loopback server's own emoji. The test brings their pictures; the SDK lists and reads them as
//! it does a backend's.

use papo_test_server::ServerEmoji;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
};

const MAX_EMOJIS: usize = 60;
const MAX_EMOJI_BYTES: usize = 256 * 1024;

/// One emoji of the server.
#[derive(Clone, uniffi::Record)]
pub struct FfiProofEmoji {
    /// Its name without colons.
    pub name: String,
    /// The format of its picture, such as `gif`.
    pub format: String,
    /// The whole encoded picture, at most 256 KiB.
    pub image: Vec<u8>,
}

#[uniffi::export]
impl FfiProductionProof {
    /// Gives the server exactly these emoji, listed in this order. Nobody is told: an account hears
    /// of them when it lists them, as it does when it signs in.
    ///
    /// # Errors
    /// Rejects more than 60 emoji and a picture of more than 256 KiB; preserves fixture closure and
    /// task failure.
    pub async fn set_emojis(
        &self,
        server: FfiProofServer,
        emojis: Vec<FfiProofEmoji>,
    ) -> Result<(), FfiError> {
        let is_too_large = |emoji: &FfiProofEmoji| emoji.image.len() > MAX_EMOJI_BYTES;
        if emojis.len() > MAX_EMOJIS || emojis.iter().any(is_too_large) {
            return Err(FfiError::InvalidInput);
        }
        let emojis = (0..)
            .zip(emojis)
            .map(|(place, emoji)| ServerEmoji {
                id: emoji_id(place),
                name: emoji.name,
                format: emoji.format,
                created_at: format!("2026-01-01T00:00:{place:02}Z"),
                image: emoji.image,
            })
            .collect();
        self.with_server(server, move |server| async move {
            server.set_emojis(emojis).await;
            Ok(())
        })
        .await
    }
}

pub(super) fn emoji_id(place: u32) -> String {
    format!("50000000-0000-4000-8000-{place:012}")
}
