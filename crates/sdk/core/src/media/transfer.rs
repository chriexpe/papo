//! Dispatch one admitted media flight and commit its representations.
//! Cache lookups, caller registration and denial handling live in service.

use super::{
    MediaData, MediaError, MediaSource, MediaStore,
    download::{denied, download},
    flights::Flight,
    index::Reference,
    relay::{Card, Download},
};
use crate::{Session, generation::Epoch};
use std::sync::{Arc, atomic::Ordering};
use tokio::sync::OwnedSemaphorePermit;

struct ForegroundWaiter<'a> {
    store: &'a MediaStore,
}

impl<'a> ForegroundWaiter<'a> {
    fn enter(store: &'a MediaStore) -> Self {
        store.foreground_waiters.fetch_add(1, Ordering::AcqRel);
        Self { store }
    }
}

impl Drop for ForegroundWaiter<'_> {
    fn drop(&mut self) {
        if self.store.foreground_waiters.fetch_sub(1, Ordering::AcqRel) == 1 {
            self.store.foreground_idle.notify_waiters();
        }
    }
}

/// Maximum time a background refresh yields to continuous foreground traffic before taking its
/// dedicated single background slot, preventing starvation while keeping bursts responsive.
const BACKGROUND_YIELD_CAP: std::time::Duration = std::time::Duration::from_millis(200);

/// Only one background refresh may queue for a server turn. A foreground
/// caller joining the same flight promotes it even while it waits here.
async fn background_slot(store: &MediaStore) -> Result<OwnedSemaphorePermit, MediaError> {
    let permit = Arc::clone(&store.background_fetches)
        .acquire_owned()
        .await
        .map_err(|_| MediaError::TaskStopped)?;
    let idle = async {
        loop {
            let notified = store.foreground_idle.notified();
            if store.foreground_waiters.load(Ordering::Acquire) == 0 {
                return;
            }
            notified.await;
        }
    };
    let _ = tokio::time::timeout(BACKGROUND_YIELD_CAP, idle).await;
    Ok(permit)
}

/// Reserve priority before queueing for a turn, then take a transfer slot at
/// dispatch. Hold both permits through storage to bound pending response bytes.
async fn acquire_fetch_admission(
    store: &MediaStore,
    source: &MediaSource,
    flight: &Flight,
    server: Option<&super::admission::Server>,
) -> Result<(OwnedSemaphorePermit, Option<OwnedSemaphorePermit>), MediaError> {
    let background = if flight.is_foreground() {
        None
    } else {
        tokio::select! {
            biased;
            () = flight.promoted_to_foreground() => None,
            permit = background_slot(store) => Some(permit?),
        }
    };
    let _waiter =
        (source.is_small_visual() && background.is_none()).then(|| ForegroundWaiter::enter(store));
    let pool = if source.is_small_visual() {
        &store.small_fetches
    } else {
        &store.fetches
    };
    let acquire = || async {
        Arc::clone(pool)
            .acquire_owned()
            .await
            .map_err(|_| MediaError::TaskStopped)
    };
    let permit = match server {
        Some(server) => server.admit(source, acquire).await?,
        None => acquire().await?,
    };
    Ok((permit, background))
}

/// Downloads `source` for `flight` and lands the outcome. It waits for a fetch slot and
/// downloads only while a request waits on it; once the bytes are in, they are stored and
/// landed under the media gate, if the flight is still registered then.
pub(super) async fn fly(session: &Session, epoch: &Epoch, source: &MediaSource, flight: Flight) {
    let store = &session.client.inner.media;
    // Wait for the server budget before taking a transfer slot. Retain the
    // permits with the response through storage to bound pending body bytes.
    let transfer = async {
        if source.is_small_visual() {
            super::admission::ready(session, epoch).await?;
        }
        let flight = &flight;
        let send = |server| async move {
            let permits = acquire_fetch_admission(store, source, flight, server).await?;
            Ok((download(session, epoch, source).await?, permits))
        };
        if matches!(source, MediaSource::External(_)) {
            return send(None).await;
        }
        let server = store.admission.server(session.account().server());
        server.request(epoch, || send(Some(&server))).await
    };
    let downloaded = tokio::select! {
        biased;
        () = flight.unwanted() => return,
        result = transfer => result,
    };
    let (response, _permits) = match downloaded {
        Ok(held) => held,
        Err(error) if !denied(&error) => {
            // A failed refetch keeps the held picture; the next connection tries again.
            store
                .refreshes
                .failed(session.account(), epoch.generation, source);
            return flight.land(Err(error));
        }
        Err(denial) => return super::service::deny(session, epoch, source, flight, denial).await,
    };
    let _gate = Arc::clone(&store.gate).write_owned().await;
    if !flight.is_current() {
        return;
    }
    let save_only = flight.save_only();
    let response = match response {
        Download::Single(response) => response,
        Download::Card(card) => {
            let Some(other) = source.companion() else {
                return flight.land(Err(MediaError::InvalidData));
            };
            let (image, avatar) = if matches!(source, MediaSource::EmbedImage { .. }) {
                (source.clone(), other)
            } else {
                (other, source.clone())
            };
            let store_field = |field: Result<_, MediaError>, key| async move {
                store_download(session, epoch, key, field?, save_only).await
            };
            let stored = Card {
                image: store_field(card.image, image).await,
                avatar: store_field(card.avatar, avatar).await,
            };
            // The generation can change while storing the second field.
            if let Err(reason) = session.inner.epochs.validate(epoch.generation) {
                return flight.land(Err(reason.into()));
            }
            return flight.land_card(stored);
        }
    };
    let stored = store_download(session, epoch, source.clone(), response, save_only).await;
    if stored.is_err() {
        store
            .refreshes
            .failed(session.account(), epoch.generation, source);
    }
    flight.land(stored);
}

/// Installs a downloaded representation and grants it to the account. Call it under the media
/// gate.
async fn store_download(
    session: &Session,
    epoch: &Epoch,
    source: MediaSource,
    mut response: papo_api::media::MediaResponse,
    save_only: bool,
) -> Result<MediaData, MediaError> {
    let store = &session.client.inner.media;
    session.inner.epochs.validate(epoch.generation)?;
    let range = super::ranges::normalize(&source, &mut response)?;
    let bytes: Arc<[u8]> = response.bytes.into();
    let text = |name| {
        response
            .headers
            .get(name)
            .and_then(|value| value.to_str().ok())
            .map(str::to_owned)
    };
    let content_type = text(reqwest::header::CONTENT_TYPE);
    // The gallery relay is private, no-store. Share the result only with
    // current waiters, without installing a file or an account grant.
    if save_only || matches!(source, MediaSource::EmbedPicture { .. }) {
        return Ok(MediaData {
            bytes,
            content_type,
            range,
        });
    }
    let digest = store.install(Arc::clone(&bytes)).await?;
    store
        .grant(
            session.clone(),
            epoch.generation,
            source,
            Reference {
                digest,
                content_type: content_type.clone(),
                range,
            },
        )
        .await?;
    session.inner.epochs.validate(epoch.generation)?;
    Ok(MediaData {
        bytes,
        content_type,
        range,
    })
}
