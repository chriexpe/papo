//! Reactions that the loopback server keeps: a client's own request then changes the totals, other
//! members can react too, and a request can be held on its way. Every observation still travels
//! through the real SDK boundary.

use std::sync::Arc;

use papo_test_server::ReactionRequest;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_seed::failure,
    reaction_records::FfiReactionEmoji,
};

#[uniffi::export]
impl FfiProductionProof {
    /// Keeps reactions from now on, starting from none: each one asked for changes its message's
    /// totals, is told to every reader and shows in the list of who reacted. Until then the
    /// loopback server accepts a reaction and changes nothing.
    ///
    /// # Errors
    /// Returns fixture closure or failure to execute the task.
    pub async fn keep_reactions(&self, server: FfiProofServer) -> Result<(), FfiError> {
        self.with_server(server, |server| async move {
            server.keep_reactions().await;
            Ok(())
        })
        .await
    }

    /// Lets this seeded member, by creation order, add a reaction or take it back. Reactions have
    /// to be kept.
    ///
    /// # Errors
    /// Rejects a member that was not seeded; preserves fixture closure, task failure and the
    /// loopback server's refusal, which covers an unknown message and an emoji that is not one.
    pub async fn react(
        &self,
        server: FfiProofServer,
        member: u32,
        message_id: String,
        emoji: FfiReactionEmoji,
        add: bool,
    ) -> Result<(), FfiError> {
        let member = self
            .seed(server)
            .member(member)?
            .id
            .ok_or(FfiError::InvalidInput)?;
        let (emoji_id, unicode) = match emoji {
            FfiReactionEmoji::Custom { emoji_id } => (Some(emoji_id), None),
            FfiReactionEmoji::Unicode { glyph } => (None, Some(glyph)),
        };
        let emoji = ReactionRequest { emoji_id, unicode };
        self.with_server(server, move |server| async move {
            server
                .react(&member, &message_id, emoji, add)
                .await
                .map_err(failure)
        })
        .await
    }

    /// Holds the next reaction that is added to this message before the loopback server has it.
    ///
    /// # Errors
    /// Returns an invalid channel index, fixture closure, task failure or barrier-installation
    /// failure.
    pub async fn hold_reaction(
        &self,
        server: FfiProofServer,
        channel: u32,
        message_id: String,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let channel = self.seed(server).channel(channel)?;
        let hold = self
            .with_server(server, move |server| async move {
                let path = format!("/channels/{channel}/messages/{message_id}/reactions");
                server
                    .hold_next_request("POST", &path)
                    .await
                    .map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }
}
