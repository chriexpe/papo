//! Physical allocation measured once per encountered file; payload sizes and separate-pass subtraction are excluded.

use super::{DiskBudget, DiskError, DiskReport};
use crate::DataRoot;
use crate::media::Space;
use std::{
    collections::{HashMap, HashSet},
    fs,
    path::Path,
};

/// Measures `root`'s allocation, `indexed` naming each content file the index holds and its
/// space, `owned` the durable files no index row names (retained GIFs).
#[cfg(test)]
pub(super) fn measure(
    root: &DataRoot,
    budget: DiskBudget,
    indexed: &HashMap<[u8; 32], Space>,
    owned: &HashSet<[u8; 32]>,
    video_space_bytes: u64,
) -> Result<DiskReport, DiskError> {
    classify(
        walk_profile(root, budget, video_space_bytes)?,
        indexed,
        owned,
    )
}

/// A walked profile before kept videos are told apart: every content file counts as ordinary
/// media, and its digest and allocation are listed.
pub(super) struct Walked {
    report: DiskReport,
    content: Vec<([u8; 32], u64)>,
}

impl Walked {
    /// The content files `indexed` doesn't name: orphans, unless something durable holds them.
    pub(super) fn unindexed(&self, indexed: &HashMap<[u8; 32], Space>) -> Vec<[u8; 32]> {
        self.content
            .iter()
            .map(|(digest, _)| *digest)
            .filter(|digest| !indexed.contains_key(digest))
            .collect()
    }
}

/// Moves each content file out of ordinary media by `indexed`: a kept video into the video
/// space, one neither the index names nor `owned` holds among the orphans. Then sets the
/// pressure.
pub(super) fn classify(
    walked: Walked,
    indexed: &HashMap<[u8; 32], Space>,
    owned: &HashSet<[u8; 32]>,
) -> Result<DiskReport, DiskError> {
    let Walked {
        mut report,
        content,
    } = walked;
    for (digest, bytes) in content {
        let bucket = match indexed.get(&digest) {
            Some(Space::Ordinary) => continue,
            Some(Space::Video) => &mut report.video_bytes,
            None if owned.contains(&digest) => continue,
            None => &mut report.orphan_bytes,
        };
        add(bucket, bytes)?;
        report.media_bytes = report
            .media_bytes
            .checked_sub(bytes)
            .ok_or(DiskError::Measurement)?;
    }
    report.update_pressure()?;
    Ok(report)
}

/// Walks `root`'s allocation. Every partial file (a stream's, or an install's for the moment it
/// takes) counts in the video space; which content files do is [`classify`]'s.
pub(super) fn walk_profile(
    root: &DataRoot,
    budget: DiskBudget,
    video_space_bytes: u64,
) -> Result<Walked, DiskError> {
    let mut content = Vec::new();
    let mut report = DiskReport {
        budget_bytes: budget.bytes,
        staging_budget_bytes: budget.staging_bytes,
        video_budget_bytes: video_space_bytes,
        ..DiskReport::default()
    };
    for name in [".lock", ".private-acl-v1"] {
        add(
            &mut report.profile_bytes,
            allocation(&root.path().join(name))?.0,
        )?;
    }
    report.database_bytes = database(&root.state())?;
    walk(&root.path().join("cache"), &mut |_, bytes, _| {
        add(&mut report.database_bytes, bytes)
    })?;
    let media = root.path().join("media");
    walk(&media, &mut |path, bytes, _| {
        if path.parent() == Some(media.as_path())
            && path
                .file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|name| {
                    [
                        "index.sqlite",
                        "index.sqlite-wal",
                        "index.sqlite-shm",
                        "index.sqlite-journal",
                    ]
                    .contains(&name)
                })
        {
            add(&mut report.database_bytes, bytes)
        } else if is_partial(path) {
            add(&mut report.video_bytes, bytes)
        } else {
            if let Some(digest) = content_digest(path) {
                content.push((digest, bytes));
            }
            add(&mut report.media_bytes, bytes)
        }
    })?;
    let outgoing = root.path().join("outgoing");
    walk(&outgoing, &mut |path, bytes, len| {
        // Published sendable blobs share their digest namespace with durable outbox rows.
        // Report identifiable staging files as a subset. Every outgoing file is protected.
        if len > crate::MAX_ATTACHMENT_BYTES
            || path
                .file_name()
                .is_some_and(|name| name.to_string_lossy().starts_with(".tmp-"))
            || path
                .strip_prefix(&outgoing)
                .ok()
                .and_then(|path| path.components().nth(1))
                .is_some_and(|account| account.as_os_str().to_string_lossy().ends_with("-export"))
        {
            add(&mut report.staging_bytes, bytes)?;
        }
        add(&mut report.outgoing_bytes, bytes)
    })?;
    Ok(Walked { report, content })
}

fn is_partial(path: &Path) -> bool {
    path.extension()
        .is_some_and(|extension| extension == "partial")
}

fn content_digest(path: &Path) -> Option<[u8; 32]> {
    crate::media::parse_digest(path.file_name()?.to_str()?)
}

pub(super) fn database(path: &Path) -> Result<u64, DiskError> {
    let mut bytes = 0;
    for suffix in ["", "-wal", "-shm", "-journal"] {
        let mut name = path.as_os_str().to_os_string();
        name.push(suffix);
        add(&mut bytes, allocation(Path::new(&name))?.0)?;
    }
    Ok(bytes)
}

fn add(total: &mut u64, bytes: u64) -> Result<(), DiskError> {
    *total = total.checked_add(bytes).ok_or(DiskError::Measurement)?;
    Ok(())
}

#[cfg(unix)]
fn allocation(path: &Path) -> Result<(u64, u64), DiskError> {
    use std::os::unix::fs::MetadataExt;
    match fs::symlink_metadata(path) {
        Ok(metadata) if metadata.is_file() => metadata
            .blocks()
            .checked_mul(512)
            .map(|n| (n, metadata.len()))
            .ok_or(DiskError::Measurement),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok((0, 0)),
        Ok(_) | Err(_) => Err(DiskError::Measurement),
    }
}

#[cfg(not(unix))]
fn allocation(path: &Path) -> Result<(u64, u64), DiskError> {
    let file = match fs::File::open(path) {
        Ok(file) => file,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok((0, 0)),
        Err(_) => return Err(DiskError::Measurement),
    };
    Ok((
        fs2::FileExt::allocated_size(&file).map_err(|_| DiskError::Measurement)?,
        file.metadata().map_err(|_| DiskError::Measurement)?.len(),
    ))
}

fn walk(
    path: &Path,
    visit: &mut impl FnMut(&Path, u64, u64) -> Result<(), DiskError>,
) -> Result<(), DiskError> {
    let entries = match fs::read_dir(path) {
        Ok(entries) => entries,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(()),
        Err(_) => return Err(DiskError::Measurement),
    };
    for entry in entries {
        let entry = entry.map_err(|_| DiskError::Measurement)?;
        let kind = match entry.file_type() {
            Ok(kind) => kind,
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => continue,
            Err(_) => return Err(DiskError::Measurement),
        };
        if kind.is_symlink() {
            return Err(DiskError::Measurement);
        }
        if kind.is_dir() {
            walk(&entry.path(), visit)?;
        } else {
            let path = entry.path();
            let (bytes, len) = allocation(&path)?;
            visit(&path, bytes, len)?;
        }
    }
    Ok(())
}
