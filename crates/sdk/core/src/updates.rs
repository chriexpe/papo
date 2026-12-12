//! App updates published as GitHub releases: whether a release newer than the running build
//! carries this build's file, and downloading that file checked against the release's SHA-256.
//! Device-level: no account, server or SDK storage is involved, and nothing is installed here.
//!
//! Owns the release query, the choice of release and file (`release`) and the checked download
//! (`download`). The client decides when to ask ([`CHECK_INTERVAL`], [`RETRY_INTERVAL`] after a
//! failed check), keeps which version the person ignores, and hands the checked file to its
//! platform's installer.

mod download;
mod release;

use std::path::{Path, PathBuf};
use std::time::Duration;

pub use release::AvailableUpdate;

/// How long after a check the next one is due.
pub const CHECK_INTERVAL: Duration = Duration::from_hours(6);
/// How long after a failed check the next one is due. A failed check never hides an update
/// already found: the client keeps what it last knew.
pub const RETRY_INTERVAL: Duration = Duration::from_mins(15);

/// Waiting for a connection, and then for each read, at most this long.
const CONNECT_TIMEOUT: Duration = Duration::from_secs(15);
const READ_TIMEOUT: Duration = Duration::from_secs(30);
/// GitHub's API refuses requests without a User-Agent; this one names nobody.
const USER_AGENT: &str = "Papo";

/// Why an update could not be checked or downloaded. Diagnostic text only.
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
#[non_exhaustive]
pub enum UpdateError {
    /// The running version, or the repository given, is not usable.
    #[error("the running version or the repository is not valid")]
    InvalidSource,
    /// GitHub could not be reached, or answered with an error.
    #[error("the release service could not be reached")]
    Unavailable,
    /// GitHub's answer, or a release's checksum file, is not usable.
    #[error("the release data is not usable")]
    InvalidRelease,
    /// The file is larger than an update can be (`download::MAX_FILE_BYTES`).
    #[error("the file is larger than an update can be")]
    TooLarge,
    /// The downloaded bytes don't match the release's SHA-256; the file was deleted.
    #[error("the downloaded file does not match the release's checksum")]
    ChecksumMismatch,
    /// The file could not be written, synced or renamed.
    #[error("the file could not be written: {0:?}")]
    Storage(std::io::ErrorKind),
}

/// Where a build's updates come from and what it is now.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpdateSource {
    /// `owner/name` on GitHub.
    repository: String,
    /// The end of the file name this build installs from, such as `-linux-x86_64.flatpak`.
    file_suffix: String,
    current: semver::Version,
}

impl UpdateSource {
    /// Updates for the build at `current_version` (with or without a leading `v`), from the
    /// releases of `repository` (`owner/name`), installing from the file whose name ends with
    /// `file_suffix`. A pre-release build is also offered newer pre-releases; a stable build only
    /// stable releases.
    /// # Errors
    /// [`UpdateError::InvalidSource`] when the version is not a semantic version, the repository
    /// is not `owner/name`, or the suffix is empty.
    pub fn new(
        repository: &str,
        file_suffix: &str,
        current_version: &str,
    ) -> Result<Self, UpdateError> {
        let current = semver::Version::parse(current_version.trim_start_matches('v'))
            .map_err(|_| UpdateError::InvalidSource)?;
        let names_one_repository = repository.split('/').count() == 2
            && repository.split('/').all(|part| {
                !part.is_empty()
                    && part
                        .chars()
                        .all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | '.'))
            });
        if !names_one_repository || file_suffix.is_empty() {
            return Err(UpdateError::InvalidSource);
        }
        Ok(Self {
            repository: repository.to_owned(),
            file_suffix: file_suffix.to_owned(),
            current,
        })
    }
}

/// Checks for and downloads updates of one build.
#[derive(Debug, Clone)]
pub struct Updates {
    source: UpdateSource,
    client: reqwest::Client,
}

impl Updates {
    /// The checker for `source`, with an HTTP client of its own: no cookies or credentials, and
    /// redirects only to GitHub's hosts over HTTPS (release files redirect to GitHub's storage).
    /// # Errors
    /// [`UpdateError::Unavailable`] when the TLS backend cannot build a client.
    pub fn new(source: UpdateSource) -> Result<Self, UpdateError> {
        let client = reqwest::Client::builder()
            .user_agent(USER_AGENT)
            .connect_timeout(CONNECT_TIMEOUT)
            .read_timeout(READ_TIMEOUT)
            .retry(reqwest::retry::never())
            .redirect(reqwest::redirect::Policy::custom(|attempt| {
                if attempt.previous().len() >= 5 {
                    attempt.error("too many redirects")
                } else if release::is_github(attempt.url()) {
                    attempt.follow()
                } else {
                    attempt.stop()
                }
            }))
            .build()
            .map_err(|_| UpdateError::Unavailable)?;
        Ok(Self { source, client })
    }

    /// The newest release that is newer than the running build, of its kind (see
    /// [`UpdateSource::new`]), and carries this build's file and its `.sha256`; none when there
    /// is no such release. Among the 100 newest releases (GitHub's largest page), so a run of
    /// pre-releases doesn't hide a stable one from a stable build.
    /// # Errors
    /// [`UpdateError::Unavailable`] when GitHub can't be reached or refuses;
    /// [`UpdateError::InvalidRelease`] when its answer can't be read.
    pub async fn latest(&self) -> Result<Option<AvailableUpdate>, UpdateError> {
        let url = format!(
            "https://api.github.com/repos/{}/releases?per_page=100",
            self.source.repository
        );
        let response = self
            .client
            .get(url)
            .header(reqwest::header::ACCEPT, "application/vnd.github+json")
            .send()
            .await
            .map_err(|_| UpdateError::Unavailable)?;
        if response.status() != reqwest::StatusCode::OK {
            return Err(UpdateError::Unavailable);
        }
        let body = response
            .bytes()
            .await
            .map_err(|_| UpdateError::Unavailable)?;
        release::newest(&body, &self.source)
    }

    /// Downloads `update`'s file into `folder` (made when missing), reporting the bytes received
    /// so far to `progress`, and returns its path once its SHA-256 matches the release's. The
    /// file is written beside as `<name>.part` and renamed only after the check; dropping the
    /// future leaves a `.part` that the next download replaces.
    /// # Errors
    /// [`UpdateError::Unavailable`] for network failures, [`UpdateError::InvalidRelease`] for an
    /// unreadable checksum file, [`UpdateError::TooLarge`], [`UpdateError::ChecksumMismatch`]
    /// (the file is deleted) and [`UpdateError::Storage`].
    pub async fn download(
        &self,
        update: &AvailableUpdate,
        folder: &Path,
        progress: impl FnMut(u64) + Send,
    ) -> Result<PathBuf, UpdateError> {
        download::checked(&self.client, update, folder, progress).await
    }
}

#[cfg(test)]
mod tests;
