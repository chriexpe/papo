//! Authorized search pages scripted over the existing loopback history, without a fixture search engine.

use std::sync::Arc;

use papo_sdk_ui::sdk;

use crate::{
    error::FfiError,
    production_proof::{FfiProductionProof, FfiProofServer},
    production_proof_hold::FfiProofHold,
    production_proof_seed::{failure, publish_all},
};

/// What one search asked the loopback server for. The server answers with the scripted rows
/// whatever that is, so this alone shows whether a filter was sent.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct FfiProofSearchRequest {
    /// The words, without the filters.
    pub text: Option<String>,
    /// The author's UUID.
    pub author: Option<String>,
    /// The UUID of the channel or direct conversation.
    pub channel_id: Option<String>,
    /// The mentioned person's UUID.
    pub mention: Option<String>,
    /// First UTC day, `YYYY-MM-DD`.
    pub date_start: Option<String>,
    /// Last UTC day, `YYYY-MM-DD`.
    pub date_end: Option<String>,
    /// What else a message must have, such as `link`.
    pub has: Option<String>,
    /// Whether a message must have a file.
    pub contains_attachment: Option<bool>,
}

#[uniffi::export]
impl FfiProductionProof {
    /// Adds silent history rows and scripts the same exact tuples as this fixture account's search page.
    ///
    /// The existing backend fixture supplies pagination only. It does not implement full-text,
    /// date, permission or presentation policy; the generated consumer still calls the real SDK.
    /// Returns the inserted message IDs in chronological order for identity assertions.
    ///
    /// # Errors
    /// Returns invalid channel/count, fixture authentication or lifecycle failure, or refusal of
    /// the typed history/search seed by the existing loopback server.
    pub async fn prepare_search(
        &self,
        server: FfiProofServer,
        channel: u32,
        count: u32,
    ) -> Result<Vec<String>, FfiError> {
        let session = self.login(server).await?;
        let user = session.inner.account().user();
        let channel_id = self.seed(server).channel(channel)?;
        let messages = self.seed(server).publish(channel, count)?;
        let rows = found(channel, &messages);
        let ids = messages
            .iter()
            .map(|message| message.id.clone().ok_or(FfiError::InvalidInput))
            .collect::<Result<Vec<_>, _>>()?;
        self.with_server(server, move |server| async move {
            server
                .seed_messages(&channel_id, messages)
                .await
                .map_err(failure)?;
            server
                .set_search_results(user, rows)
                .await
                .map_err(failure)?;
            Ok(ids)
        })
        .await
    }

    /// As [`Self::prepare_search`], but the account hears of each message as it is written. An SDK
    /// that knows a conversation up to its newest message goes only to messages that it heard of.
    /// Works before the first login too.
    ///
    /// # Errors
    /// Returns invalid channel/count, fixture closure or task failure, or refusal of the typed
    /// history/search seed by the existing loopback server.
    pub async fn publish_found_messages(
        &self,
        server: FfiProofServer,
        channel: u32,
        count: u32,
    ) -> Result<Vec<String>, FfiError> {
        let user = self
            .registered_user(server)
            .parse()
            .map_err(|_| FfiError::InvalidInput)?;
        let messages = self.seed(server).publish(channel, count)?;
        let rows = found(channel, &messages);
        self.with_server(server, move |server| async move {
            server
                .set_search_results(user, rows)
                .await
                .map_err(failure)?;
            publish_all(server, messages).await
        })
        .await
    }

    /// Lets every search of the account find these messages, which the channel has already. As a
    /// backend, the server tells only the words of each, and nothing of its files and its cards.
    ///
    /// # Errors
    /// Returns invalid channel/message, or fixture closure or task failure.
    pub async fn find_messages(
        &self,
        server: FfiProofServer,
        channel: u32,
        message_ids: Vec<String>,
    ) -> Result<(), FfiError> {
        let user = self
            .registered_user(server)
            .parse()
            .map_err(|_| FfiError::InvalidInput)?;
        self.with_server(server, move |server| async move {
            let mut messages = Vec::with_capacity(message_ids.len());
            for id in message_ids {
                messages.push(server.message(&id).await.map_err(failure)?);
            }
            server
                .set_search_results(user, found(channel, &messages))
                .await
                .map_err(failure)
        })
        .await
    }

    /// Every request for search results since the last call, in order. Each page is one.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn take_search_requests(
        &self,
        server: FfiProofServer,
    ) -> Result<Vec<FfiProofSearchRequest>, FfiError> {
        self.with_server(server, |server| async move {
            let requests = server.take_search_requests().await;
            Ok(requests
                .into_iter()
                .map(|(_, request, _)| FfiProofSearchRequest {
                    text: request.text,
                    author: request.author,
                    channel_id: request.channel_id,
                    mention: request.mention,
                    date_start: request.date_start,
                    date_end: request.date_end,
                    has: request.has,
                    contains_attachment: request.contains_attachment,
                })
                .collect())
        })
        .await
    }

    /// Holds the next answer to a search, after the server has made it.
    ///
    /// # Errors
    /// Returns fixture closure, task failure or inability to install the barrier.
    pub async fn hold_next_search(
        &self,
        server: FfiProofServer,
    ) -> Result<Arc<FfiProofHold>, FfiError> {
        let hold = self
            .with_server(server, |server| async move {
                server
                    .hold_next_rest("POST", "/search")
                    .await
                    .map_err(failure)
            })
            .await?;
        self.make_hold(hold)
    }

    /// Answers the next search with a server error.
    ///
    /// # Errors
    /// Returns fixture closure or task failure.
    pub async fn fail_next_search(&self, server: FfiProofServer) -> Result<(), FfiError> {
        self.with_server(server, |server| async move {
            server
                .fail_next_rest("POST", "/search", 500)
                .await
                .map_err(failure)
        })
        .await
    }

    /// Replaces a fixture message's embeds through the existing typed gateway update.
    /// Detached viewers retain their original message while the SDK applies this embed change.
    ///
    /// # Errors
    /// Rejects a title above 16 KiB, a missing/invalid message, or a closed/failed fixture.
    pub async fn set_message_embed_title(
        &self,
        server: FfiProofServer,
        message_id: String,
        title: String,
    ) -> Result<(), FfiError> {
        if title.len() > 16 * 1024 {
            return Err(FfiError::InvalidInput);
        }
        self.with_server(server, move |server| async move {
            server
                .set_message_embeds(
                    &message_id,
                    vec![sdk::Embed {
                        source_type: Some("custom".into()),
                        title: Some(title),
                        ..sdk::Embed::default()
                    }],
                )
                .await
                .map_err(failure)
        })
        .await
    }
}

/// How a search tells of these messages of the channel.
fn found(channel: u32, messages: &[sdk::Message]) -> Vec<sdk::SearchResult> {
    messages
        .iter()
        .map(|message| sdk::SearchResult {
            r#type: Some("message".into()),
            id: message.id.clone(),
            content: message.content.clone(),
            channel_id: message.channel_id.clone(),
            channel_name: Some(format!("boundary-channel-{channel:04}")),
            author_id: message.author_id.clone(),
            author_username: Some("member-00000".into()),
            created_at: message.created_at.clone(),
            ..sdk::SearchResult::default()
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use std::time::Duration;

    use super::*;
    use crate::{
        production_proof::FfiProofConfig,
        search::{FfiSearch, FfiSearchError},
        search_draft::{FfiDateOrder, FfiDateWords, FfiSearchCalendar, FfiSearchScope},
        test_support::{MemorySecrets, TestResult},
        timeline_config::FfiTimeZone,
    };

    /// Searches for `raw` on the whole server.
    async fn search(surface: &FfiSearch, raw: &str) -> Result<usize, FfiSearchError> {
        let draft = surface.read(
            raw.into(),
            FfiSearchScope::Server,
            FfiSearchCalendar {
                today: "2026-01-02".into(),
                order: FfiDateOrder::DayFirst,
                words: FfiDateWords::English,
            },
        )?;
        let page = surface
            .search(draft, FfiTimeZone::Fixed { seconds_east: 0 })
            .await?;
        Ok(page.results()?.snapshot().items.len())
    }

    #[test]
    fn a_search_is_told_held_and_refused() -> TestResult {
        let directory = tempfile::tempdir()?;
        let proof = FfiProductionProof::open(
            directory.path().to_string_lossy().into_owned(),
            FfiProofConfig {
                messages_per_channel: 1,
                members: 2,
                channels: 2,
            },
            Arc::new(MemorySecrets::default()),
        )?;
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()?;
        let result = runtime.block_on(async {
            let server = FfiProofServer::Primary;
            proof.prepare_search(server, 0, 2).await?;
            let session = proof.login(server).await?;
            tokio::time::timeout(
                Duration::from_secs(10),
                proof.wait_online(Arc::clone(&session)),
            )
            .await??;
            let surface = session.open_search()?;

            assert_eq!(search(&surface, "bread after:2026-01-01").await?, 0);
            let asked = proof.take_search_requests(server).await?;
            assert_eq!(asked.len(), 1);
            assert_eq!(asked[0].text.as_deref(), Some("bread"));
            assert_eq!(asked[0].date_start.as_deref(), Some("2026-01-02"));
            assert_eq!(asked[0].author, None);
            assert_eq!(asked[0].has, None);
            assert_eq!(proof.take_search_requests(server).await?.len(), 0);

            proof.fail_next_search(server).await?;
            assert!(matches!(
                search(&surface, "bread").await,
                Err(FfiSearchError::Failure { .. })
            ));

            let hold = proof.hold_next_search(server).await?;
            let released = async {
                tokio::time::timeout(Duration::from_secs(10), hold.wait_started()).await??;
                hold.release();
                TestResult::Ok(())
            };
            let (found, released) = tokio::join!(search(&surface, "bread"), released);
            released?;
            assert_eq!(found?, 2);

            let published = proof.publish_found_messages(server, 1, 3).await?;
            assert_eq!(search(&surface, "butter").await?, 3);
            proof
                .find_messages(server, 1, published[..1].to_vec())
                .await?;
            assert_eq!(search(&surface, "has:link has:file").await?, 1);
            let asked = proof.take_search_requests(server).await?;
            let last = asked.last().ok_or("no search was asked for")?;
            assert_eq!(last.has.as_deref(), Some("link"));
            assert_eq!(last.contains_attachment, Some(true));
            Ok(())
        });
        proof.shutdown()?;
        result
    }
}
