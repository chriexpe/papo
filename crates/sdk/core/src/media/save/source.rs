//! What a save writes out (an attachment's original, or an embed's relayed picture) and where
//! its bytes come from: the account's cache when it holds them, else the backend. Writing them
//! is `save`'s.

use std::sync::Arc;

use super::MAX_SAVE_BYTES;
use super::{SaveFailure, failure_of};
use crate::media::{
    MediaError, MediaSource,
    flights::{self, Demand},
    service,
};
use crate::{Session, Uuid, generation::Epoch};

impl crate::media::MediaService {
    /// Saves one relayed gallery picture under this account's normal save policy.
    #[must_use]
    pub fn save_embed_picture(
        &self,
        embed: Uuid,
        picture: Uuid,
        target: super::SaveTarget,
    ) -> super::MediaSave {
        self.start_save(Saving::EmbedPicture { embed, picture }, target)
    }
}

/// What a save writes out.
pub(super) enum Saving {
    /// An attachment's original.
    Attachment(Uuid),
    /// One gallery cell at its immutable picture ID.
    EmbedPicture { embed: Uuid, picture: Uuid },
    /// An embed's relayed picture at a revision.
    EmbedImage { embed: Uuid, revision: String },
}

impl Saving {
    /// The UUID its partial file is named after.
    pub(super) fn id(&self) -> Uuid {
        match self {
            Saving::EmbedPicture { picture, .. } => *picture,
            Saving::Attachment(id) | Saving::EmbedImage { embed: id, .. } => *id,
        }
    }

    /// The cache's source for it.
    pub(super) fn source(&self) -> MediaSource {
        match self {
            Saving::Attachment(id) => MediaSource::Attachment(*id),
            Saving::EmbedPicture { embed, picture } => MediaSource::EmbedPicture {
                embed: *embed,
                picture: *picture,
            },
            Saving::EmbedImage { embed, revision } => MediaSource::EmbedImage {
                embed: *embed,
                revision: revision.clone(),
            },
        }
    }
}

/// Where the original's bytes come from.
pub(super) enum Source {
    /// This account's cached copy, read whole.
    Cached(Arc<[u8]>),
    /// The backend's answer, streamed.
    Streamed(papo_api::media::MediaBody),
}

/// The original's source: the account's cache when it holds it, else the backend's answer.
pub(super) async fn open_source(
    session: &Session,
    epoch: &Epoch,
    saving: &Saving,
) -> Result<Source, SaveFailure> {
    let source = saving.source();
    let store = &session.client.inner.media;
    let attachment = loop {
        let cached = store
            .cached_reference(session, epoch, &source, true)
            .await
            .map_err(|error| failure_of(&error))?;
        if let Some((_, data)) = cached {
            return Ok(Source::Cached(data.bytes));
        }
        if let Saving::Attachment(attachment) = saving {
            break *attachment;
        }
        // Still pictures can share a bounded response with a display reader.
        // A save alone leaves no cache reference. Recheck after invalidation.
        let waiting = service::join(session, epoch, &source, Demand::Save)
            .map_err(|error| failure_of(&error))?;
        if let Some(result) = flights::landed(waiting, &source).await {
            return result
                .map(|data| Source::Cached(data.bytes))
                .map_err(|error| failure_of(&error));
        }
    };
    // Streaming a save has its own destination and can proceed alongside a player paused
    // on this source. Observe the same flight as other readers until the answer arrives.
    let joined = store
        .flights
        .join(session.account(), epoch.generation, &source)
        .map_err(|error| failure_of(&error))?;
    let rest = crate::scoped_request::authenticated(session, epoch)
        .await
        .map_err(|error| failure_of(&error.into()))?;
    let server = store.admission.server(session.account().server());
    let opened = server
        .request(epoch, || async {
            tokio::time::timeout(
                session.client.inner.config.request_timeout,
                rest.attachment_body(attachment, MAX_SAVE_BYTES),
            )
            .await
            .map_err(|_| crate::ClientError::Timeout)?
            .map(Source::Streamed)
            .map_err(MediaError::Transport)
        })
        .await;
    match opened {
        Ok(opened) => Ok(opened),
        Err(error) => {
            if crate::media::download::denied(&error) {
                crate::media::service::deny_save(session, epoch, &source, joined, error.clone())
                    .await;
            }
            Err(failure_of(&error))
        }
    }
}
