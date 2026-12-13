//! Video storage (Settings › Conversations › Media; Christian, 2026-12-13): the space set aside
//! for videos that were watched to the end, apart from the media cache, so a long video never
//! pushes pictures out. A video bigger than the space still plays; it just isn't kept. Off keeps
//! none. Owns the value, its size, its saved form and handing it to the SDK in order; the SDK
//! keeps and evicts (`ClientHandle::set_video_space`).

use std::sync::{
    Arc,
    atomic::{AtomicU64, Ordering},
};

/// How much space watched videos are kept in.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum VideoStorage {
    /// No video is kept: each one streams again.
    Off,
    /// 256 MB.
    Small,
    /// 512 MB.
    #[default]
    Medium,
    /// 1 GB.
    Large,
}

impl VideoStorage {
    /// Every choice, in the menu's order.
    pub(crate) const ALL: [VideoStorage; 4] = [
        VideoStorage::Off,
        VideoStorage::Small,
        VideoStorage::Medium,
        VideoStorage::Large,
    ];

    /// The space in bytes; zero when off.
    pub(crate) fn bytes(self) -> u64 {
        const MIB: u64 = 1024 * 1024;
        match self {
            VideoStorage::Off => 0,
            VideoStorage::Small => 256 * MIB,
            VideoStorage::Medium => 512 * MIB,
            VideoStorage::Large => 1024 * MIB,
        }
    }

    /// How it is saved.
    pub(crate) fn saved(self) -> &'static str {
        match self {
            VideoStorage::Off => "off",
            VideoStorage::Small => "256mb",
            VideoStorage::Medium => "512mb",
            VideoStorage::Large => "1gb",
        }
    }

    /// The choice saved as `saved`, when it is one.
    pub(crate) fn of_saved(saved: &str) -> Option<VideoStorage> {
        VideoStorage::ALL
            .into_iter()
            .find(|choice| choice.saved() == saved)
    }
}

/// Hands the latest choice to the SDK. Each change starts an apply, but applies run one at a
/// time and each sends the latest choice, so two quick changes can't land in the wrong order.
#[derive(Clone, Debug)]
pub(crate) struct SpaceApplier {
    latest_bytes: Arc<AtomicU64>,
    applying: Arc<tokio::sync::Mutex<()>>,
}

impl Default for SpaceApplier {
    fn default() -> Self {
        Self {
            latest_bytes: Arc::new(AtomicU64::new(VideoStorage::default().bytes())),
            applying: Arc::default(),
        }
    }
}

impl SpaceApplier {
    /// Makes `choice` the one the next apply sends.
    pub(crate) fn want(&self, choice: VideoStorage) {
        self.latest_bytes.store(choice.bytes(), Ordering::Relaxed);
    }

    /// Gives the SDK the latest choice; a failure is logged, and the next change tries again.
    pub(crate) async fn apply(self, client: papo_sdk::ClientHandle) {
        let _one_at_a_time = self.applying.lock().await;
        let bytes = self.latest_bytes.load(Ordering::Relaxed);
        if let Err(error) = client.set_video_space(bytes).await {
            log::warn!("the video storage space was not applied: {error}");
        }
    }
}

#[cfg(test)]
mod tests {
    //! The saved form and the sizes.
    use super::VideoStorage;

    #[test]
    fn every_choice_reads_back_from_its_saved_form() {
        for choice in VideoStorage::ALL {
            assert_eq!(VideoStorage::of_saved(choice.saved()), Some(choice));
        }
        assert_eq!(VideoStorage::of_saved("2gb"), None);
    }

    #[test]
    fn the_default_is_the_sdks_and_off_keeps_nothing() {
        assert_eq!(
            VideoStorage::default().bytes(),
            papo_sdk::DEFAULT_VIDEO_BYTES
        );
        assert_eq!(VideoStorage::Off.bytes(), 0);
        let sizes = VideoStorage::ALL.map(VideoStorage::bytes);
        assert!(sizes.is_sorted(), "the menu grows from Off to 1 GB");
    }
}
