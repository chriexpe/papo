//! Running received media's work off the UI thread (`docs/papo-desktop.md` §5): a read takes
//! the SDK's held copy of a picture and decodes it, holding one of `media_store`'s decode
//! slots; a copy the SDK does not hold turns it into a download, which holds no slot (the SDK
//! admits downloads) and drops its bytes, so the picture is read again in a slot. A cancel
//! stops a read's decode and drops a download's SDK request. Gallery responses are no-store:
//! the read fetches and decodes them directly while holding its bounded slot.
//!
//! What to run and what lands are `media_store`'s; which pictures views want is
//! `received_media`'s.

use std::sync::Arc;
use std::time::Duration;

use papo_sdk::MediaSource;
use tokio::sync::watch;

use super::Shell;
use crate::media_store::{Fetch, Job, MediaOf, Phase};

impl Shell {
    /// Starts `jobs` off the UI thread: a read takes the SDK's held copy and decodes it (a copy
    /// the SDK does not hold turns it into a download), a download asks the SDK to fetch one and
    /// then reads again. Each lands in the store, which may ask for more.
    pub(super) fn run_media_jobs(&mut self, jobs: Vec<Job>) {
        let (Some(sdk), Some(images)) = (self.sdk.clone(), self.images.clone()) else {
            self.media.dropped(&jobs);
            return;
        };
        for job in jobs {
            // A sample's bytes are bundled (`crate::showroom`): no session, no download.
            if crate::showroom::is_sample(job.key.account) {
                let (cancel, cancelled) = watch::channel(false);
                self.gif_places.cancels.insert((job.key, job.fetch), cancel);
                let updates = sdk.updates();
                let (images, scale) = (Arc::clone(&images), self.scale);
                sdk.run(move |_client| async move {
                    let outcome = match crate::showroom::bytes_of(job.key.id) {
                        Some(bytes) => decode(job, bytes, &images, scale, &cancelled).await,
                        None => Read::Decoded(None, 0),
                    };
                    updates.send(move |shell| shell.media_read(job, outcome));
                });
                continue;
            }
            let Some(source) = self.media_source(job) else {
                self.media.dropped(&[job]);
                continue;
            };
            let (cancel, cancelled) = watch::channel(false);
            self.gif_places.cancels.insert((job.key, job.fetch), cancel);
            let updates = sdk.updates();
            let pace = self.picture_pace.clone();
            match job.phase {
                Phase::Read => {
                    let (images, scale) = (Arc::clone(&images), self.scale);
                    sdk.run(move |client| async move {
                        let outcome =
                            read(&client, job, source, &images, scale, cancelled, &pace).await;
                        updates.send(move |shell| shell.media_read(job, outcome));
                    });
                }
                Phase::Download => {
                    sdk.run(move |client| async move {
                        let outcome = download(&client, job, source, cancelled, &pace)
                            .await
                            .map(drop);
                        updates.send(move |shell| shell.media_downloaded(job, outcome));
                    });
                }
            }
        }
    }

    /// Where `job`'s bytes come from: an attachment's thumbnail or original, the account's own
    /// GIF copy, else the exact source its preview or GIF tile names. None for a clip, whose frames are the video
    /// store's.
    fn media_source(&self, job: Job) -> Option<MediaSource> {
        match (job.key.of, job.fetch) {
            (MediaOf::Attachment, Fetch::Thumbnail) => Some(MediaSource::Thumbnail(job.key.id)),
            (MediaOf::Attachment, Fetch::Original | Fetch::Animation) => {
                Some(MediaSource::Attachment(job.key.id))
            }
            (
                MediaOf::Gallery { .. }
                | MediaOf::EmbedAvatar { .. }
                | MediaOf::EmbedPicture { .. }
                | MediaOf::External { .. },
                _,
            ) => self.relayed.get(&job.key).cloned(),
            (MediaOf::OwnedGif, _) => Some(MediaSource::OwnedGif(job.key.id)),
            (MediaOf::EmbedClip, _) => None,
        }
    }

    /// Read `job` ended with `outcome`. Returns whether what shows changed.
    fn media_read(&mut self, job: Job, outcome: Read) -> bool {
        // A row may have left between the cache lookup and this UI update.
        // Its cancelled read must not turn into a new download.
        let active = self
            .gif_places
            .cancels
            .remove(&(job.key, job.fetch))
            .is_some();
        self.mark_warm_dirty();
        let outcome = if active { outcome } else { Read::Cancelled };
        let (jobs, changed) = match outcome {
            Read::Decoded(image, animated_bytes) => {
                (self.media.landed(job, image, animated_bytes), true)
            }
            Read::NotHeld => (self.media.missed(job), false),
            Read::Cancelled => (self.media.cancelled(job), false),
        };
        self.run_media_jobs(jobs);
        changed
    }

    /// Download `job` ended: `held` when the SDK now holds its picture, which is read next.
    /// Returns whether what shows changed.
    fn media_downloaded(&mut self, job: Job, outcome: Result<(), DownloadError>) -> bool {
        self.gif_places.cancels.remove(&(job.key, job.fetch));
        let (jobs, changed) = match outcome {
            Ok(()) => (self.media.downloaded(job), false),
            Err(DownloadError::Failed) => (self.media.landed(job, None, 0), true),
            Err(DownloadError::Cancelled) => (self.media.cancelled(job), false),
        };
        self.run_media_jobs(jobs);
        changed
    }
}

/// How a read ended.
pub(super) enum Read {
    /// Decoded: the picture (none when it failed) and an animation's live decoded bytes.
    Decoded(Option<rune::Image>, u64),
    /// The SDK holds no copy: download it.
    NotHeld,
    /// Its row or GIF left before it ended.
    Cancelled,
}

/// Why a download ended without a picture.
#[derive(Clone, Copy)]
enum DownloadError {
    /// It could not be fetched.
    Failed,
    /// Its row or GIF left before it ended.
    Cancelled,
}

/// Reads and decodes one picture in its slot. A gallery response is never
/// installed on disk, so a second cache lookup could never satisfy that read.
pub(super) async fn read(
    client: &papo_sdk::ClientHandle,
    job: Job,
    source: MediaSource,
    images: &rune::ImageCache,
    scale: f32,
    cancelled: watch::Receiver<bool>,
    pace: &super::picture_pace::Pace,
) -> Read {
    if matches!(source, MediaSource::EmbedPicture { .. }) {
        return match download(client, job, source, cancelled.clone(), pace).await {
            Ok(bytes) => decode(job, bytes, images, scale, &cancelled).await,
            Err(DownloadError::Cancelled) => Read::Cancelled,
            Err(DownloadError::Failed) => Read::Decoded(None, 0),
        };
    }
    if *cancelled.borrow() {
        return Read::Cancelled;
    }
    let Ok(session) = client.session(job.key.account) else {
        return Read::Decoded(None, 0);
    };
    let Ok(held) = session.media().cached(source).await else {
        return Read::NotHeld;
    };
    decode(job, held.value.bytes, images, scale, &cancelled).await
}

/// Decode limits for animations: keep small animations eagerly decoded in memory and stream
/// frames on demand once the decoded frame set would exceed 4 MiB.
pub(super) const fn streaming_animation_limits() -> rune::ImageLimits {
    rune::ImageLimits::new().with_stream_animations_over(4 * 1024 * 1024)
}

/// Fit the requested long edge while preserving the upright source dimensions for the viewer.
fn load_picture(
    job: Job,
    bytes: impl Into<Arc<[u8]>>,
    images: &rune::ImageCache,
    scale: f32,
) -> rune::Image {
    let bounds = [job.box_pt; 2];
    match job.fetch {
        Fetch::Animation => images.load_resized_with_limits(
            bytes,
            bounds,
            scale,
            rune::SurfaceFit::Fit,
            streaming_animation_limits(),
        ),
        Fetch::Thumbnail | Fetch::Original => {
            images.load_resized(bytes, bounds, scale, rune::SurfaceFit::Fit)
        }
    }
}

/// Decodes `bytes`, `job`'s picture, at the job's box; an animation only when it is one.
async fn decode(
    job: Job,
    bytes: impl Into<Arc<[u8]>>,
    images: &rune::ImageCache,
    scale: f32,
    cancelled: &watch::Receiver<bool>,
) -> Read {
    let image = load_picture(job, bytes, images, scale);
    let Some(image) = decoded_cancellable(image, cancelled).await else {
        return Read::Cancelled;
    };
    match job.fetch {
        Fetch::Animation if image.is_animated() => {
            let animated = crate::media_store::decoded_bytes(&image);
            Read::Decoded(Some(image), animated)
        }
        // Rune fell back to a single still frame (or failed): keep the still rather than
        // retaining a duplicate still as `animated`.
        Fetch::Animation => Read::Decoded(None, 0),
        Fetch::Thumbnail | Fetch::Original => Read::Decoded(Some(image), 0),
    }
}

/// Fetch once, with one bounded retry for recoverable errors. Cacheable downloads
/// release the bytes before posting to the UI. Gallery reads decode them directly.
async fn download(
    client: &papo_sdk::ClientHandle,
    job: Job,
    source: MediaSource,
    mut cancelled: watch::Receiver<bool>,
    pace: &super::picture_pace::Pace,
) -> Result<Arc<[u8]>, DownloadError> {
    let paced = !matches!(source, MediaSource::External(_) | MediaSource::OwnedGif(_));
    let fetch = async {
        for attempt in 0..2 {
            if paced {
                pace.admit().await;
            }
            let Ok(session) = client.session(job.key.account) else {
                return Err(DownloadError::Failed);
            };
            match session.media().fetch(source.clone()).await {
                Ok(data) => return Ok(data.value.bytes),
                Err(error) => {
                    if !paced || !pace.recoverable(&error).await || attempt == 1 {
                        break;
                    }
                }
            }
        }
        Err(DownloadError::Failed)
    };
    tokio::select! {
        biased;
        _ = cancelled.wait_for(|cancelled| *cancelled) => Err(DownloadError::Cancelled),
        result = fetch => result,
    }
}

/// `image` once decoded, unless `cancelled` turns true first.
async fn decoded_cancellable(
    image: rune::Image,
    cancelled: &watch::Receiver<bool>,
) -> Option<rune::Image> {
    while !image.is_ready() {
        if *cancelled.borrow() {
            return None;
        }
        tokio::time::sleep(Duration::from_millis(8)).await;
    }
    (!*cancelled.borrow()).then_some(image)
}

#[test]
fn a_downsampled_original_keeps_its_source_dimensions_for_the_viewer() {
    use crate::media_store::{MediaKey, MediaStore, Want};
    use papo_sdk_ui::{MediaBox, MediaFit};

    let mut store = MediaStore::default();
    let key = MediaKey::attachment(crate::showroom::account(), papo_sdk::Uuid::from_u128(1));
    let job = store.want([Want {
        key,
        thumbnail: false,
        drawn: MediaBox {
            width_pt: 64.0,
            height_pt: 48.0,
            fit: MediaFit::Fill,
        },
        scale: 1.0,
        hidden: false,
        box_pt: 64.0,
        box_px: 64.0,
        gif: false,
    }])[0];
    let mut bytes = std::io::Cursor::new(Vec::new());
    image::DynamicImage::new_rgb8(480, 360)
        .write_to(&mut bytes, image::ImageFormat::Png)
        .unwrap();
    let images = rune::ImageCache::new(Arc::new(|| {}));
    let image = load_picture(job, bytes.into_inner(), &images, 1.0);
    assert_eq!(image.wait().unwrap(), [64, 48]);
    store.landed(job, Some(image), 0);
    assert_eq!(store.original_px(key), Some([480.0, 360.0]));
}
