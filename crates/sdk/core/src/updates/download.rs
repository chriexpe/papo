//! Downloading an update's file and checking it: the release's `.sha256` first, then the file
//! streamed into `<name>.part` and hashed as it arrives, renamed to its name only when the hash
//! matches. File writes run on blocking threads, never on a Tokio worker.
//!
//! Owns the bytes and the check; which file and which addresses are `release`'s.

use std::fs::File;
use std::io::Write;
use std::path::{Path, PathBuf};

use sha2::{Digest, Sha256};
use url::Url;

use super::{AvailableUpdate, UpdateError};

/// No update file is larger than this (the desktop bundle is about 70 MB).
pub(super) const MAX_FILE_BYTES: u64 = 1024 * 1024 * 1024;
/// A checksum file is one line.
const MAX_CHECKSUM_BYTES: usize = 4096;

pub(super) async fn checked(
    client: &reqwest::Client,
    update: &AvailableUpdate,
    folder: &Path,
    mut progress: impl FnMut(u64) + Send,
) -> Result<PathBuf, UpdateError> {
    let expected = expected_sha256(client, &update.checksum_url).await?;
    let part = folder.join(format!("{}.part", update.file_name));
    let done = folder.join(&update.file_name);

    let mut response = client
        .get(update.file_url.clone())
        .header(reqwest::header::ACCEPT, "application/octet-stream")
        .send()
        .await
        .map_err(|_| UpdateError::Unavailable)?;
    if response.status() != reqwest::StatusCode::OK {
        return Err(UpdateError::Unavailable);
    }
    if response
        .content_length()
        .is_some_and(|length| length > MAX_FILE_BYTES)
    {
        return Err(UpdateError::TooLarge);
    }

    let file = {
        let folder = folder.to_owned();
        let part = part.clone();
        blocking(move || {
            std::fs::create_dir_all(&folder)?;
            File::create(&part)
        })
        .await?
    };
    let mut hasher = Sha256::new();
    // On an error the file is closed here, before its `.part` is removed.
    let written = match stream_into(&mut response, file, &mut hasher, &mut progress).await {
        Ok(file) => blocking(move || file.sync_all()).await,
        Err(error) => Err(error),
    };
    if let Err(error) = written {
        discard(part).await;
        return Err(error);
    }
    if format!("{:x}", hasher.finalize()) != expected {
        discard(part).await;
        return Err(UpdateError::ChecksumMismatch);
    }
    let renamed = done.clone();
    blocking(move || std::fs::rename(&part, &renamed)).await?;
    Ok(done)
}

/// Writes the response's body to `file` and into `hasher`, reporting the bytes received so far;
/// returns the file, every byte written, or the first failure.
async fn stream_into(
    response: &mut reqwest::Response,
    mut file: File,
    hasher: &mut Sha256,
    progress: &mut (impl FnMut(u64) + Send),
) -> Result<File, UpdateError> {
    let mut received: u64 = 0;
    while let Some(chunk) = response
        .chunk()
        .await
        .map_err(|_| UpdateError::Unavailable)?
    {
        received = received.saturating_add(chunk.len() as u64);
        if received > MAX_FILE_BYTES {
            return Err(UpdateError::TooLarge);
        }
        hasher.update(&chunk);
        file = blocking(move || file.write_all(&chunk).map(|()| file)).await?;
        progress(received);
    }
    Ok(file)
}

async fn expected_sha256(client: &reqwest::Client, url: &Url) -> Result<String, UpdateError> {
    let response = client
        .get(url.clone())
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
    if body.len() > MAX_CHECKSUM_BYTES {
        return Err(UpdateError::InvalidRelease);
    }
    sha256_of_checksum_file(&body).ok_or(UpdateError::InvalidRelease)
}

/// The SHA-256 in a checksum file as `sha256sum` writes it (`<hex>  <name>`, or the hex alone),
/// in lower case; none when the file doesn't start with one.
pub(super) fn sha256_of_checksum_file(body: &[u8]) -> Option<String> {
    let text = std::str::from_utf8(body).ok()?;
    let hex = text.split_whitespace().next()?;
    let is_sha256 = hex.len() == 64 && hex.chars().all(|c| c.is_ascii_hexdigit());
    is_sha256.then(|| hex.to_ascii_lowercase())
}

/// Runs file work on a blocking thread.
async fn blocking<T: Send + 'static>(
    work: impl FnOnce() -> std::io::Result<T> + Send + 'static,
) -> Result<T, UpdateError> {
    match tokio::task::spawn_blocking(work).await {
        Ok(Ok(value)) => Ok(value),
        Ok(Err(error)) => Err(UpdateError::Storage(error.kind())),
        Err(_) => Err(UpdateError::Storage(std::io::ErrorKind::Other)),
    }
}

/// Removes a `.part` that won't be used; a failure leaves it for the next download to replace.
async fn discard(part: PathBuf) {
    let _ = blocking(move || std::fs::remove_file(&part)).await;
}
