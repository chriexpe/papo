//! One bounded authenticated emoji page, moving inline image bytes into the shared media store.

use super::{MediaError, MediaService, MediaSource, index::Reference};
use crate::{Generated, HistoryCursor};
use base64::Engine;
use std::sync::Arc;

/// One metadata-only emoji entry; encoded image bytes are retrieved through its account-scoped source.
#[derive(Clone)]
pub struct EmojiMetadata {
    /// Stable backend emoji UUID.
    pub id: crate::Uuid,
    /// Backend emoji name.
    pub name: String,
    /// Encoded image format; clients choose decoders.
    pub format: String,
    /// Exact creation timestamp, preserved for pagination.
    pub created_at: String,
    /// Reference to the shared encoded store.
    pub source: MediaSource,
}
/// One bounded server emoji page with exact tuple pagination.
#[derive(Clone)]
pub struct EmojiPage {
    /// At most 25 metadata-only entries.
    pub emojis: Vec<EmojiMetadata>,
    /// Exact continuation boundary, absent after the last page.
    pub next_cursor: Option<HistoryCursor>,
}

impl MediaService {
    /// Installs the image of `emoji`, one this session just created (the backend answers with
    /// it inline), as a listing would; returns what the catalog keeps of it.
    /// # Errors
    /// Returns invalid data, a revoked generation, or file and index failures.
    pub(crate) async fn install_emoji(
        &self,
        emoji: papo_api::wire::Emoji,
    ) -> Result<EmojiMetadata, MediaError> {
        self.run(move |session, epoch| async move {
            install_page(&session, epoch.generation, vec![emoji])
                .await?
                .pop()
                .ok_or(MediaError::InvalidData)
        })
        .await
    }

    /// Fetches one authenticated page and commits each image's scoped ref; retains no base64 roster.
    /// # Errors
    /// Returns invalid pages, revoked generations, backend, file or index failures.
    pub async fn emojis(
        &self,
        cursor: Option<HistoryCursor>,
    ) -> Result<Generated<EmojiPage>, MediaError> {
        self.run(move |session, epoch| async move {
            let rest = crate::scoped_request::authenticated(&session, &epoch).await?;
            let query = cursor.as_ref().map(|cursor| papo_api::Cursor {
                since: &cursor.created_at,
                last_id: Some(&cursor.id),
                order: Some(papo_api::HistoryOrder::Asc),
            });
            let page = tokio::select! {
                biased;
                ()=epoch.cancel.cancelled()=>return Err(crate::ClientError::Superseded.into()),
                result=session.client.inner.request(rest.emojis(query.as_ref()))=>result?,
            };
            let images = page.emojis.ok_or(MediaError::InvalidData)?;
            if images.len() > 25 || page.has_more.is_none() {
                return Err(MediaError::InvalidData);
            }
            let emojis = install_page(&session, epoch.generation, images).await?;
            let next_cursor = if page.has_more == Some(true) {
                let last = emojis.last().ok_or(MediaError::InvalidData)?;
                let next = HistoryCursor {
                    created_at: last.created_at.clone(),
                    id: last.id.to_string(),
                };
                if cursor
                    .as_ref()
                    .is_some_and(|old| old.created_at == next.created_at && old.id == next.id)
                {
                    return Err(MediaError::InvalidData);
                }
                Some(next)
            } else {
                None
            };
            session.inner.epochs.validate(epoch.generation)?;
            Ok(Generated {
                generation: epoch.generation,
                value: EmojiPage {
                    emojis,
                    next_cursor,
                },
            })
        })
        .await
    }
}

struct DecodedEmoji {
    meta: EmojiMetadata,
    bytes: Vec<u8>,
}

fn decode_emoji(mut image: papo_api::wire::Emoji) -> Result<DecodedEmoji, MediaError> {
    let id = image
        .id
        .as_deref()
        .ok_or(MediaError::InvalidData)?
        .parse()
        .map_err(|_| MediaError::InvalidData)?;
    let created_at = image.created_at.take().ok_or(MediaError::InvalidData)?;
    chrono::DateTime::parse_from_rfc3339(&created_at).map_err(|_| MediaError::InvalidData)?;
    let name = image.name.take().ok_or(MediaError::InvalidData)?;
    let format = image.format.take().ok_or(MediaError::InvalidData)?;
    let source = MediaSource::Emoji {
        id,
        revision: created_at.clone(),
    };
    let raw = image.image_blob.take().ok_or(MediaError::InvalidData)?;
    if raw.len() > 350_000 {
        return Err(MediaError::TooLarge);
    }
    let bytes = base64::engine::general_purpose::STANDARD
        .decode(raw)
        .map_err(|_| MediaError::InvalidData)?;
    if bytes.len() > 256 * 1024 {
        return Err(MediaError::TooLarge);
    }
    Ok(DecodedEmoji {
        meta: EmojiMetadata {
            id,
            name,
            format,
            created_at,
            source,
        },
        bytes,
    })
}

/// A pin covers both the verified content and its numbered staging file until publication.
/// A cancelled or interrupted installation leaves only collectible, unreferenced files.
struct PreparedPage {
    entries: Vec<(EmojiMetadata, Reference)>,
    staged: Vec<super::files::Staged>,
    pins: Vec<super::pins::ReadPin>,
}

impl PreparedPage {
    async fn prepare(
        store: &super::MediaStore,
        images: Vec<papo_api::wire::Emoji>,
    ) -> Result<Self, MediaError> {
        let decoded = tokio::task::spawn_blocking(move || {
            let mut entries = Vec::with_capacity(images.len());
            let mut payloads = std::collections::BTreeMap::new();
            for image in images {
                let DecodedEmoji { meta, bytes } = decode_emoji(image)?;
                let digest = super::files::content_digest(&bytes);
                payloads.insert(digest, bytes);
                let reference = Reference {
                    digest,
                    content_type: Some(format!("image/{}", meta.format)),
                    range: None,
                };
                entries.push((meta, reference));
            }
            Ok::<_, MediaError>((entries, payloads))
        })
        .await
        .map_err(|_| MediaError::TaskStopped)??;
        let (entries, payloads) = decoded;
        let pins = {
            let _gate = store.gate.read().await;
            payloads
                .keys()
                .map(|digest| store.pins.pin(*digest))
                .collect()
        };
        let root = store.root.clone();
        let lease = Arc::clone(&store.lease);
        tokio::task::spawn_blocking(move || {
            let _lease = lease;
            let mut staged = Vec::new();
            for (digest, bytes) in payloads {
                if let Some(file) = super::files::stage(&root, digest, &bytes)? {
                    staged.push(file);
                }
            }
            Ok(Self {
                entries,
                staged,
                pins,
            })
        })
        .await
        .map_err(|_| MediaError::TaskStopped)?
    }

    async fn publish(
        self,
        session: &crate::Session,
        generation: crate::Generation,
    ) -> Result<Vec<EmojiMetadata>, MediaError> {
        let store = &session.client.inner.media;
        let gate = Arc::clone(&store.gate).write_owned().await;
        session.inner.epochs.validate(generation)?;
        // Check the current account grants only here. Clear or eviction may have run during staging.
        let keys = self
            .entries
            .iter()
            .map(|(meta, _)| super::index::source_key(&meta.source))
            .collect::<Result<Vec<_>, _>>()?;
        let held = store
            .references_for_sources(session.account(), keys.clone())
            .await?;
        drop(self.pins);
        let _gate = if self.staged.is_empty() {
            gate
        } else {
            let owner = store.clone();
            tokio::task::spawn_blocking(move || {
                for file in self.staged {
                    file.publish(&owner.root, &owner.pins)?;
                }
                Ok::<_, MediaError>(gate)
            })
            .await
            .map_err(|_| MediaError::TaskStopped)??
        };
        let entries = self.entries;
        let mut metas = Vec::with_capacity(entries.len());
        let mut grants = Vec::new();
        for ((meta, reference), key) in entries.into_iter().zip(keys) {
            if held.get(&key) != Some(&reference) {
                grants.push((meta.source.clone(), reference));
            }
            metas.push(meta);
        }
        session
            .client
            .inner
            .media
            .grant_batch(session.clone(), generation, grants)
            .await?;
        session.inner.epochs.validate(generation)?;
        Ok(metas)
    }
}

async fn install_page(
    session: &crate::Session,
    generation: crate::Generation,
    images: Vec<papo_api::wire::Emoji>,
) -> Result<Vec<EmojiMetadata>, MediaError> {
    if images.is_empty() {
        return Ok(Vec::new());
    }
    PreparedPage::prepare(&session.client.inner.media, images)
        .await?
        .publish(session, generation)
        .await
}

#[cfg(test)]
mod tests {
    //! Exercise the boundary between staging, concurrent maintenance and final admission.
    use super::*;
    use crate::media::{
        Space,
        race_tests::{client, session},
    };
    use std::time::{Duration, SystemTime};

    fn emoji() -> papo_api::wire::Emoji {
        papo_api::wire::Emoji {
            id: Some(crate::Uuid::from_u128(7).to_string()),
            created_at: Some("2026-01-01T00:00:00Z".into()),
            format: Some("png".into()),
            name: Some("fixture".into()),
            image_blob: Some("AQID".into()),
            ..Default::default()
        }
    }

    #[test]
    fn staging_survives_collection_and_an_unchanged_file_needs_a_current_grant() {
        let directory = tempfile::tempdir().unwrap();
        let mut client = client(&directory);
        client
            .block_on(async {
                let owner = session(&client, 1).await;
                let store = &owner.client.inner.media;
                let generation = owner.generation();
                let page = PreparedPage::prepare(store, vec![emoji()]).await.unwrap();
                let source = page.entries[0].0.source.clone();
                let path = store.root.media_content(&page.entries[0].1.digest);
                assert!(!path.exists());
                store
                    .collect_at(Duration::ZERO, SystemTime::UNIX_EPOCH)
                    .await
                    .unwrap();
                page.publish(&owner, generation).await.unwrap();
                let again = PreparedPage::prepare(store, vec![emoji()]).await.unwrap();
                assert_eq!(again.staged.len(), 0);
                assert_eq!(store.evict_one(Space::Ordinary).await.unwrap(), None);
                store.clear_refs(owner.account()).await.unwrap();
                assert!(path.exists());
                assert!(
                    store
                        .reference(owner.account(), &source)
                        .await
                        .unwrap()
                        .is_none()
                );
                again.publish(&owner, generation).await.unwrap();
                assert_eq!(
                    owner
                        .media()
                        .cached(source)
                        .await
                        .unwrap()
                        .value
                        .bytes
                        .as_ref(),
                    [1, 2, 3]
                );
            })
            .unwrap();
        client.shutdown().unwrap();
    }

    #[test]
    fn interrupted_staging_is_collectible_after_restart_without_adopting_content() {
        let directory = tempfile::tempdir().unwrap();
        let mut first = client(&directory);
        let (source, path) = first
            .block_on(async {
                let owner = session(&first, 1).await;
                let store = &owner.client.inner.media;
                let page = PreparedPage::prepare(store, vec![emoji()]).await.unwrap();
                let path = store.root.media_content(&page.entries[0].1.digest);
                (page.entries[0].0.source.clone(), path)
            })
            .unwrap();
        first.shutdown().unwrap();
        drop(first);
        let parent = path.parent().unwrap();
        let partial = std::fs::read_dir(parent)
            .unwrap()
            .next()
            .unwrap()
            .unwrap()
            .path();
        assert!(
            partial
                .file_name()
                .unwrap()
                .to_str()
                .unwrap()
                .contains(".partial.")
        );
        let unrelated = path.with_extension("partial.other");
        std::fs::write(&unrelated, []).unwrap();
        let mut second = client(&directory);
        second
            .block_on(async {
                let owner = session(&second, 1).await;
                let store = &owner.client.inner.media;
                store
                    .collect_at(Duration::ZERO, SystemTime::UNIX_EPOCH)
                    .await
                    .unwrap();
                assert!(!path.exists() && !partial.exists() && unrelated.exists());
                assert!(
                    store
                        .reference(owner.account(), &source)
                        .await
                        .unwrap()
                        .is_none()
                );
                install_page(&owner, owner.generation(), vec![emoji()])
                    .await
                    .unwrap();
                assert!(owner.media().cached(source).await.is_ok());
            })
            .unwrap();
        second.shutdown().unwrap();
    }
}
