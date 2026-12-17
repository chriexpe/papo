//! Revocable media capabilities and credential-separated fetching; immutable files and refs live below.

use super::{
    MediaData, MediaError, MediaSource, MediaStore,
    download::{authoritative_absence, denied, download},
    flights::{self, Flight, Joined},
    index::Reference,
};
use crate::{Generated, Session, generation::Epoch};
use std::sync::{Arc, atomic::Ordering};

/// Account-scoped encoded media service. No API accepts a local digest as proof of access.
#[derive(Clone)]
pub struct MediaService {
    pub(super) session: Session,
}

impl Session {
    /// Gets this account's media capability. Existing handles are revoked on account replacement.
    #[must_use]
    pub fn media(&self) -> MediaService {
        MediaService {
            session: self.clone(),
        }
    }
}

impl MediaService {
    /// Reads only this account's previously authorized reference, without waiting on the
    /// network. An avatar read this way is still refetched once per launch in the background,
    /// as [`MediaService::fetch`] does.
    /// # Errors
    /// Returns unavailable, damaged content/index, or revoked/stale session failures.
    pub async fn cached(&self, source: MediaSource) -> Result<Generated<MediaData>, MediaError> {
        self.run(move |session, epoch| async move {
            let store = &session.client.inner.media;
            let (_, value) = store
                .cached_reference(&session, &epoch, &source, false)
                .await?
                .ok_or(MediaError::Unavailable)?;
            session.inner.epochs.validate(epoch.generation)?;
            refresh_once(&session, &epoch, &source)?;
            Ok(Generated {
                generation: epoch.generation,
                value,
            })
        })
        .await
    }

    /// Returns a scoped cached representation or fetches it.
    ///
    /// The disk answers first: a held representation never waits for a fetch slot. A missing one
    /// joins the download already running for it, or starts one, which alone takes a slot.
    /// Dropping the returned future stops this request waiting at once; the download stops once
    /// no request waits on it. An avatar is refetched once per launch in the background; the
    /// server icon is never downloaded (the server's metadata read keeps it).
    /// # Errors
    /// Returns lifecycle, backend/provider, size, filesystem or rebuildable storage failures.
    pub async fn fetch(&self, source: MediaSource) -> Result<Generated<MediaData>, MediaError> {
        let caller = tokio_util::sync::CancellationToken::new();
        let _dropped = caller.clone().drop_guard();
        self.run(move |session, epoch| async move {
            let store = &session.client.inner.media;
            loop {
                if let Some((_, value)) = store
                    .cached_reference(&session, &epoch, &source, true)
                    .await?
                {
                    refresh_once(&session, &epoch, &source)?;
                    return Ok(Generated {
                        generation: epoch.generation,
                        value,
                    });
                }
                match source {
                    MediaSource::Emoji { .. } => {
                        return missing_emoji(&session, &epoch, &source).await;
                    }
                    MediaSource::ServerIcon | MediaSource::OwnedGif(_) => {
                        return Err(MediaError::Unavailable);
                    }
                    _ => {}
                }
                if store
                    .refreshes
                    .is_absent(session.account(), epoch.generation, &source)
                {
                    return Err(MediaError::Unavailable);
                }
                let waiting = join(&session, &epoch, &source, true)?;
                let landed = tokio::select! {
                    biased;
                    () = caller.cancelled() => return Err(MediaError::TaskStopped),
                    landed = flights::landed(waiting) => landed,
                };
                // None: invalidated or let go before it landed, so the disk is looked at again.
                if let Some(outcome) = landed {
                    return outcome.map(|value| Generated {
                        generation: epoch.generation,
                        value,
                    });
                }
            }
        })
        .await
    }

    /// Wakes when one of this account's changing pictures (the server icon, a person's or a
    /// webhook's avatar) now reads differently: it appeared, changed or is gone. Whoever shows
    /// one, or shows it missing, reads it again. The same picture fetched again wakes nothing.
    #[must_use]
    pub fn changes(&self) -> tokio::sync::watch::Receiver<u64> {
        self.session.inner.media_changes.subscribe()
    }

    /// Each change [`MediaService::changes`] counts, by the picture that changed, so whoever
    /// shows many reads again only that one. The 256 newest are kept: a receiver further behind
    /// gets `Lagged`, and reads again every picture it shows.
    #[must_use]
    pub fn changed_sources(&self) -> tokio::sync::broadcast::Receiver<MediaSource> {
        self.session.inner.media_changed.subscribe()
    }

    /// Collects unreferenced encoded files after the 24-hour recovery grace period.
    /// # Errors
    /// Returns revoked session or filesystem/index failures.
    pub async fn collect_orphans(&self) -> Result<(), MediaError> {
        self.run(|session, _epoch| async move {
            session
                .client
                .inner
                .media
                .collect(std::time::Duration::from_hours(24))
                .await
        })
        .await
    }

    /// Retires this account's encoded cache refs; other accounts' shared bytes remain protected.
    /// Credentials, durable drafts/operations, favorites and exported files are unaffected.
    /// # Errors
    /// Returns revoked session, index or filesystem failure. Subsequent fetches may refill the cache.
    pub async fn clear_cache(&self) -> Result<(), MediaError> {
        self.run(|session, _epoch| async move {
            session
                .client
                .inner
                .media
                .clear_refs(session.account())
                .await
        })
        .await
    }

    pub(super) async fn run<T, F, Fut>(&self, action: F) -> Result<T, MediaError>
    where
        T: Send + 'static,
        F: FnOnce(Session, Epoch) -> Fut + Send + 'static,
        Fut: std::future::Future<Output = Result<T, MediaError>> + Send + 'static,
    {
        let session = self.session.clone();
        let token = session.inner.tasks.token();
        self.session
            .client
            .dispatch(async move {
                let task = tokio::spawn(async move {
                    let _token = token;
                    let epoch = session.inner.epochs.current();
                    session.inner.epochs.validate(epoch.generation)?;
                    // An admitted file/index commit retains its task and gate if its caller is canceled.
                    action(session, epoch).await
                });
                Ok(task
                    .await
                    .map_err(|_| MediaError::TaskStopped)
                    .and_then(std::convert::identity))
            })
            .await?
    }
}

/// A place in the flight for `source`, starting it (and its download) when none runs.
fn join(
    session: &Session,
    epoch: &Epoch,
    source: &MediaSource,
    foreground: bool,
) -> Result<tokio::sync::watch::Receiver<flights::Landing>, MediaError> {
    let store = &session.client.inner.media;
    Ok(
        match store.flights.join_with_priority(
            session.account(),
            epoch.generation,
            source,
            foreground,
        )? {
            Joined::Waiting(waiting) => waiting,
            Joined::Started(flight, waiting) => {
                // A download of a changing picture is this launch's fetch of it.
                store
                    .refreshes
                    .claim(session.account(), epoch.generation, source);
                let token = session.inner.tasks.token();
                let (session, epoch, source) = (session.clone(), epoch.clone(), source.clone());
                tokio::spawn(async move {
                    let _token = token;
                    fly(&session, &epoch, &source, flight).await;
                });
                waiting
            }
        },
    )
}

/// After a read of a held avatar: the first read this launch refetches it in the background,
/// waiting on its flight so the download goes on without a reader.
fn refresh_once(session: &Session, epoch: &Epoch, source: &MediaSource) -> Result<(), MediaError> {
    let store = &session.client.inner.media;
    if !store
        .refreshes
        .claim(session.account(), epoch.generation, source)
    {
        return Ok(());
    }
    let waiting = join(session, epoch, source, false)?;
    let token = session.inner.tasks.token();
    tokio::spawn(async move {
        let _token = token;
        flights::landed(waiting).await;
    });
    Ok(())
}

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

/// Acquires a bounded download slot, separating small interactive visual media (thumbnails,
/// avatars, embed images — each strictly capped at `SMALL_VISUAL_LIMIT_BYTES`) from full-size
/// attachments and prioritizing foreground requests over background refreshes without starving
/// background work indefinitely.
async fn acquire_fetch_admission(
    store: &MediaStore,
    source: &MediaSource,
    flight: &Flight,
) -> Option<(
    Result<tokio::sync::OwnedSemaphorePermit, tokio::sync::AcquireError>,
    Option<tokio::sync::OwnedSemaphorePermit>,
)> {
    let pool = if source.is_small_visual() {
        &store.small_fetches
    } else {
        &store.fetches
    };
    loop {
        if flight.is_foreground() {
            let _waiter = source
                .is_small_visual()
                .then(|| ForegroundWaiter::enter(store));
            let permit = tokio::select! {
                biased;
                () = flight.unwanted() => return None,
                permit = Arc::clone(pool).acquire_owned() => permit,
            };
            return Some((permit, None));
        }
        // Background refresh: cap concurrency to 1 and yield briefly while foreground small-media
        // requests wait, promoting immediately if a foreground caller joins this flight.
        let bg_permit = tokio::select! {
            biased;
            () = flight.unwanted() => return None,
            () = flight.promoted_to_foreground() => continue,
            permit = Arc::clone(&store.background_fetches).acquire_owned() => match permit {
                Ok(permit) => permit,
                Err(error) => return Some((Err(error), None)),
            },
        };
        let mut promoted = false;
        let yield_deadline = tokio::time::Instant::now() + BACKGROUND_YIELD_CAP;
        while store.foreground_waiters.load(Ordering::Acquire) > 0 {
            let notified = store.foreground_idle.notified();
            if store.foreground_waiters.load(Ordering::Acquire) == 0 {
                break;
            }
            tokio::select! {
                biased;
                () = flight.unwanted() => return None,
                () = flight.promoted_to_foreground() => {
                    promoted = true;
                    break;
                }
                () = tokio::time::sleep_until(yield_deadline) => break,
                () = notified => {}
            }
        }
        if promoted {
            drop(bg_permit);
            continue;
        }
        let permit = tokio::select! {
            biased;
            () = flight.unwanted() => return None,
            () = flight.promoted_to_foreground() => {
                drop(bg_permit);
                continue;
            }
            permit = Arc::clone(pool).acquire_owned() => permit,
        };
        return Some((permit, Some(bg_permit)));
    }
}

/// Downloads `source` for `flight` and lands the outcome. It waits for a fetch slot and
/// downloads only while a request waits on it; once the bytes are in, they are stored and
/// landed under the media gate, if the flight is still registered then.
async fn fly(session: &Session, epoch: &Epoch, source: &MediaSource, flight: Flight) {
    let store = &session.client.inner.media;
    let Some((admission, _bg_admission)) = acquire_fetch_admission(store, source, &flight).await
    else {
        return;
    };
    // The slot is held until the bytes are stored, so the downloaded bodies waiting for the
    // media gate stay as few as the slots.
    let Ok(_admission) = admission else {
        return flight.land(Err(MediaError::TaskStopped));
    };
    let downloaded = tokio::select! {
        biased;
        () = flight.unwanted() => return,
        downloaded = download(session, epoch, source) => downloaded,
    };
    let response = match downloaded {
        Ok(response) => response,
        Err(error) if !denied(&error) => {
            // A failed refetch keeps the held picture; the next connection tries again.
            store
                .refreshes
                .failed(session.account(), epoch.generation, source);
            return flight.land(Err(error));
        }
        Err(denial) => return deny(session, epoch, source, flight, denial).await,
    };
    let _gate = Arc::clone(&store.gate).write_owned().await;
    if !flight.is_current() {
        return;
    }
    let stored = store_download(session, epoch, source.clone(), response).await;
    if stored.is_err() {
        store
            .refreshes
            .failed(session.account(), epoch.generation, source);
    }
    flight.land(stored);
}

/// `flight`'s download was denied. The denial removes what this account holds of `source` (its
/// family) under the same rule a success stores by: only while the flight is still the
/// registered one, under the media gate, so an older download answering late leaves a newer
/// picture alone (a profile's, another download's). It lands first, so its waiters get the
/// denial instead of looking again; nothing comes between, the gate is held.
pub(super) async fn deny(
    session: &Session,
    epoch: &Epoch,
    source: &MediaSource,
    flight: Flight,
    denial: MediaError,
) {
    let absent = authoritative_absence(&denial);
    revoke_if_current(session, epoch, source, absent, move || {
        if !flight.is_current() {
            return false;
        }
        flight.land(Err(denial));
        true
    })
    .await;
}

/// Saves observe the same registration. When another reader owns it, its completion or
/// invalidation fences the save's answer just as dropping a superseded owned flight does.
pub(super) async fn deny_save(
    session: &Session,
    epoch: &Epoch,
    source: &MediaSource,
    joined: Joined,
    denial: MediaError,
) {
    match joined {
        Joined::Started(flight, _) => deny(session, epoch, source, flight, denial).await,
        Joined::Waiting(waiting) => {
            let absent = authoritative_absence(&denial);
            revoke_if_current(session, epoch, source, absent, || {
                matches!(*waiting.borrow(), flights::Landing::Pending)
            })
            .await;
        }
    }
}

async fn revoke_if_current(
    session: &Session,
    epoch: &Epoch,
    source: &MediaSource,
    authoritative_absent: bool,
    current: impl FnOnce() -> bool,
) {
    let store = &session.client.inner.media;
    let _gate = store.gate.write().await;
    if session.inner.epochs.validate(epoch.generation).is_err() || !current() {
        return;
    }
    if authoritative_absent {
        store
            .refreshes
            .mark_absent(session.account(), epoch.generation, source);
    }
    if let Err(failure) = store.revoke_family(session, epoch.generation, source).await {
        super::report_disk_fault(&session.client, &failure);
    }
}

/// Installs a downloaded representation and grants it to the account. Call it under the media
/// gate.
async fn store_download(
    session: &Session,
    epoch: &Epoch,
    source: MediaSource,
    mut response: papo_api::media::MediaResponse,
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
    if matches!(source, MediaSource::EmbedPicture { .. }) {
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

/// An emoji image the store lacks: it has no route of its own, only the server's list carries
/// it, so list again (throttled, `emoji_catalog`) and look once more, also when another listing
/// may have stored it meanwhile.
async fn missing_emoji(
    session: &Session,
    epoch: &Epoch,
    source: &MediaSource,
) -> Result<Generated<MediaData>, MediaError> {
    crate::emoji_catalog::refresh_for_missing_image(session, source).await;
    let (_, value) = session
        .client
        .inner
        .media
        .cached_reference(session, epoch, source, false)
        .await?
        .ok_or(MediaError::Unavailable)?;
    session.inner.epochs.validate(epoch.generation)?;
    Ok(Generated {
        generation: epoch.generation,
        value,
    })
}
