//! The message sources an owned GIF was saved from, kept in its durable record, so the GIFs of
//! messages can say whether this account already keeps them as favorites. Acquisition records them;
//! the record's other fields, its references and the bytes stay in `persistence`.

use super::{Origin, OwnedGif, OwnedGifError, OwnedGifSource, persistence};
use crate::{ExpressionService, OutgoingError, Uuid};
use rusqlite::{Transaction, params};
use serde::{Deserialize, Serialize};

/// How many sources one owned GIF remembers, the most recent kept.
const MAX_SAVED_SOURCES: usize = 16;

/// A source as the record keeps it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub(crate) enum SavedSource {
    Attachment(Uuid),
    EmbedImage { embed: Uuid, revision: String },
}

impl From<&OwnedGifSource> for SavedSource {
    fn from(source: &OwnedGifSource) -> Self {
        match source {
            OwnedGifSource::Attachment(id) => Self::Attachment(*id),
            OwnedGifSource::EmbedImage { embed, revision } => Self::EmbedImage {
                embed: *embed,
                revision: revision.clone(),
            },
        }
    }
}

impl Origin {
    /// Adds `source` as the most recent one this GIF was saved from.
    pub(super) fn remember(&mut self, source: SavedSource) {
        self.sources.retain(|held| *held != source);
        self.sources.push(source);
        let excess = self.sources.len().saturating_sub(MAX_SAVED_SOURCES);
        self.sources.drain(..excess);
    }
}

/// Writes `origin`'s sources into its existing record.
pub(super) fn record(tx: &Transaction<'_>, origin: &Origin) -> Result<(), OutgoingError> {
    tx.execute(
        "UPDATE expression_media SET payload=?4 WHERE server_id=?1 AND user_id=?2 AND id=?3",
        params![
            origin.account.server().as_bytes(),
            origin.account.user().as_bytes(),
            origin.gif.id.as_bytes(),
            serde_json::to_vec(origin).map_err(|_| OutgoingError::InvalidData)?
        ],
    )?;
    Ok(())
}

impl ExpressionService {
    /// The owned GIF this account keeps as a favorite that was saved from `source`, if any:
    /// [`Self::saved_owned_gifs`] for one source.
    /// # Errors
    /// Returns invalid input, a closed account or a durable read failure.
    pub async fn saved_owned_gif(
        &self,
        source: OwnedGifSource,
    ) -> Result<Option<OwnedGif>, OwnedGifError> {
        let mut saved = self.saved_owned_gifs(vec![source]).await?;
        Ok(saved.pop().flatten())
    }

    /// For each of `sources`, the owned GIF this account keeps as a favorite that was saved from
    /// it, if any, at the same index: what the messages' GIFs on a screen show as already saved.
    /// One durable read answers them all. A GIF taken out of the favorites, or saved by another
    /// account, is not found.
    /// # Errors
    /// Returns invalid input (any source), a closed account or a durable read failure.
    pub async fn saved_owned_gifs(
        &self,
        sources: Vec<OwnedGifSource>,
    ) -> Result<Vec<Option<OwnedGif>>, OwnedGifError> {
        for source in &sources {
            source.clone().media()?;
        }
        let wanted: Vec<SavedSource> = sources.iter().map(SavedSource::from).collect();
        if wanted.is_empty() {
            return Ok(Vec::new());
        }
        let account = self.session.account();
        let registry = self.session.client.inner.registry.clone();
        super::run(&self.session, async move {
            // Decoding and matching stay on the storage thread with the read.
            Ok(registry
                .readers
                .query(registry.path.clone(), move |tx| {
                    let mut rows = tx.prepare(
                        "SELECT m.id,m.digest,m.payload FROM expression_media m
                         WHERE m.server_id=?1 AND m.user_id=?2 AND EXISTS(
                             SELECT 1 FROM expression_media_refs r
                             WHERE r.server_id=m.server_id AND r.user_id=m.user_id
                             AND r.gif_id=m.id AND r.kind='favorite')
                         ORDER BY m.id",
                    )?;
                    let rows = rows
                        .query_map(
                            params![account.server().as_bytes(), account.user().as_bytes()],
                            |row| {
                                Ok((
                                    row.get::<_, Vec<u8>>(0)?,
                                    row.get::<_, Vec<u8>>(1)?,
                                    row.get::<_, Vec<u8>>(2)?,
                                ))
                            },
                        )?
                        .collect::<Result<Vec<_>, _>>()?;
                    Ok(match_sources(account, &wanted, rows))
                })
                .await??)
        })
        .await
    }
}

/// For each of `wanted`, the first of the favorite `rows` (id, digest, record) saved from it.
fn match_sources(
    account: crate::AccountId,
    wanted: &[SavedSource],
    rows: Vec<(Vec<u8>, Vec<u8>, Vec<u8>)>,
) -> Result<Vec<Option<OwnedGif>>, OutgoingError> {
    let mut saved = vec![None; wanted.len()];
    for (id, digest, payload) in rows {
        let id = Uuid::from_slice(&id).map_err(|_| OutgoingError::InvalidData)?;
        let origin = persistence::decode(account, id, &digest, &payload)?;
        for (source, found) in wanted.iter().zip(saved.iter_mut()) {
            if found.is_none() && origin.sources.contains(source) {
                *found = Some(origin.gif.clone());
            }
        }
    }
    Ok(saved)
}
