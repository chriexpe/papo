//! People who type on the loopback server. Every observation still travels through the real SDK
//! boundary, which also ends typing that nothing renews.

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_seed::failure,
};

#[uniffi::export]
impl FfiProductionProof {
    /// Tells everyone that a seeded member types in this channel, or no longer does.
    ///
    /// # Errors
    /// Rejects a channel or member that was not seeded; preserves fixture closure and task failure.
    pub async fn set_typing(
        &self,
        server: FfiProofServer,
        channel: u32,
        member: u32,
        is_typing: bool,
    ) -> Result<(), FfiError> {
        let seed = self.seed(server);
        let channel = seed.channel(channel)?;
        let member = seed.member(member)?.id.ok_or(FfiError::InvalidInput)?;
        self.with_server(server, move |server| async move {
            server
                .set_typing(&member, &channel, is_typing)
                .await
                .map_err(failure)
        })
        .await
    }

    /// Gives a seeded member words of their own to be shown while they type, and announces them.
    ///
    /// # Errors
    /// Rejects a member that was not seeded; preserves fixture closure and task failure.
    pub async fn set_typing_phrase(
        &self,
        server: FfiProofServer,
        member: u32,
        phrase: String,
    ) -> Result<(), FfiError> {
        let member = self
            .seed(server)
            .member(member)?
            .id
            .ok_or(FfiError::InvalidInput)?;
        self.with_server(server, move |server| async move {
            server
                .set_typing_phrase(&member, &phrase)
                .await
                .map_err(failure)
        })
        .await
    }
}
