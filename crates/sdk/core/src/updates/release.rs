//! Reading GitHub's release list and choosing the update: the newest release of the build's kind
//! that is newer than it and carries its file and that file's `.sha256`. Pure: the bytes in,
//! the choice out.
//!
//! Owns what a usable release is (version, file name, addresses on GitHub's hosts); fetching is
//! `updates`'s and downloading `download`'s.

use serde::Deserialize;
use url::Url;

use super::{UpdateError, UpdateSource};

/// The hosts a release's files may be fetched from or redirected to.
const GITHUB_HOSTS: [&str; 4] = [
    "github.com",
    "api.github.com",
    "objects.githubusercontent.com",
    "release-assets.githubusercontent.com",
];

/// A release newer than the running build, with the file this build installs from.
#[derive(Debug, Clone, PartialEq, Eq)]
#[non_exhaustive]
pub struct AvailableUpdate {
    /// The release's version, without the tag's `v` (`2.0.1`, `2.1.0-alpha.2`).
    pub version: String,
    /// The release notes, as written on GitHub (Markdown); empty when there are none.
    pub notes: String,
    /// The file's name, which the download keeps.
    pub file_name: String,
    /// The file's size as GitHub states it.
    pub size_bytes: u64,
    pub(super) file_url: Url,
    pub(super) checksum_url: Url,
}

#[cfg(any(test, feature = "test-support"))]
impl AvailableUpdate {
    /// A release of `version` with a made-up file on GitHub, for clients' tests.
    /// # Panics
    /// Never: the addresses are fixed and valid.
    #[must_use]
    pub fn for_test(version: &str) -> Self {
        let file_name = format!("Papo-{version}-linux-x86_64.flatpak");
        let base = "https://github.com/chriexpe/papo-frontend/releases/download";
        let url = |name: &str| {
            #[expect(clippy::expect_used, reason = "a fixed, valid address")]
            Url::parse(&format!("{base}/v{version}/{name}")).expect("a valid address")
        };
        Self {
            version: version.to_owned(),
            notes: format!("Notes for {version}"),
            file_url: url(&file_name),
            checksum_url: url(&format!("{file_name}.sha256")),
            file_name,
            size_bytes: 70_000_000,
        }
    }
}

#[derive(Deserialize)]
struct WireRelease {
    tag_name: String,
    #[serde(default)]
    draft: bool,
    #[serde(default)]
    body: Option<String>,
    #[serde(default)]
    assets: Vec<WireAsset>,
}

#[derive(Deserialize)]
struct WireAsset {
    name: String,
    size: u64,
    browser_download_url: String,
}

/// The update in GitHub's release list `body` for `source`; none when no release qualifies.
/// Releases that can't be used (a tag that isn't a version, a missing or unsafe file) are passed
/// over, not errors.
pub(super) fn newest(
    body: &[u8],
    source: &UpdateSource,
) -> Result<Option<AvailableUpdate>, UpdateError> {
    let releases: Vec<WireRelease> =
        serde_json::from_slice(body).map_err(|_| UpdateError::InvalidRelease)?;
    let mut best: Option<(semver::Version, AvailableUpdate)> = None;
    for release in releases {
        let Some((version, update)) = usable(release, source) else {
            continue;
        };
        let newer_than_best = best.as_ref().is_none_or(|(known, _)| version > *known);
        if newer_than_best {
            best = Some((version, update));
        }
    }
    Ok(best.map(|(_, update)| update))
}

fn usable(
    release: WireRelease,
    source: &UpdateSource,
) -> Option<(semver::Version, AvailableUpdate)> {
    if release.draft {
        return None;
    }
    let version = semver::Version::parse(release.tag_name.trim_start_matches('v')).ok()?;
    // A stable build stays on stable releases; a pre-release build follows pre-releases too.
    let kind_fits = version.pre.is_empty() || !source.current.pre.is_empty();
    if !kind_fits || version <= source.current {
        return None;
    }
    let file = release
        .assets
        .iter()
        .find(|asset| asset.name.ends_with(&source.file_suffix) && is_safe_name(&asset.name))?;
    let checksum_name = format!("{}.sha256", file.name);
    let checksum = release
        .assets
        .iter()
        .find(|asset| asset.name == checksum_name)?;
    let file_url = github_url(&file.browser_download_url)?;
    let checksum_url = github_url(&checksum.browser_download_url)?;
    let update = AvailableUpdate {
        version: version.to_string(),
        notes: release.body.unwrap_or_default(),
        file_name: file.name.clone(),
        size_bytes: file.size,
        file_url,
        checksum_url,
    };
    Some((version, update))
}

/// A name that stays a plain file inside the download folder.
fn is_safe_name(name: &str) -> bool {
    !name.is_empty()
        && !name.starts_with('.')
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | '.' | '+'))
}

fn github_url(address: &str) -> Option<Url> {
    let url = Url::parse(address).ok()?;
    is_github(&url).then_some(url)
}

/// Whether `url` is HTTPS on one of GitHub's hosts, with no credentials in it.
pub(super) fn is_github(url: &Url) -> bool {
    url.scheme() == "https"
        && url.username().is_empty()
        && url.password().is_none()
        && url.port().is_none()
        && url
            .host_str()
            .is_some_and(|host| GITHUB_HOSTS.contains(&host))
}
