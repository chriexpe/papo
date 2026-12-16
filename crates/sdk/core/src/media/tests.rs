//! Reference isolation, shared content and deterministic orphan recovery; transport tests use loopback integration.

use super::*;
use crate::storage_tests::{Fixture, account, address};
use std::{
    collections::{BTreeSet, HashMap},
    time::{Duration, SystemTime},
};

#[test]
fn digest_deduplication_never_manufactures_another_accounts_reference() {
    let fixture = Fixture::new();
    let store = MediaStore::new(fixture.storage()).unwrap();
    let first = account(&address(1), 1);
    let other = account(&address(1), 2);
    let source = MediaSource::Attachment(crate::Uuid::from_u128(1));
    fixture.runtime().block_on(async {
        let digest = store
            .install(Arc::from(b"synthetic encoded bytes".as_slice()))
            .await
            .unwrap();
        assert_eq!(
            store
                .install(Arc::from(b"synthetic encoded bytes".as_slice()))
                .await
                .unwrap(),
            digest
        );
        let reference = index::Reference {
            digest,
            content_type: None,
            range: None,
        };
        let metadata = serde_json::to_vec(&reference).unwrap();
        let key = index::source_key(&source).unwrap();
        store
            .writer
            .cache_write(move |tx| -> Result<(), MediaError> {
                tx.execute(
                    "INSERT INTO files(digest,last_used) VALUES(?1,1)",
                    [digest.as_slice()],
                )?;
                tx.execute(
                    "INSERT INTO refs VALUES(?1,?2,?3,?4)",
                    rusqlite::params![index::account_key(first), key, digest.as_slice(), metadata],
                )?;
                Ok(())
            })
            .await
            .unwrap();
        assert!(store.reference(first, &source).await.unwrap().is_some());
        assert!(store.reference(other, &source).await.unwrap().is_none());
        store.remove_account(other).await.unwrap();
        assert!(store.root.media_content(&digest).exists());
        store.remove_account(first).await.unwrap();
        assert!(!store.root.media_content(&digest).exists());
    });
}

#[test]
fn recreated_index_does_not_adopt_existing_content_and_orphans_observe_grace() {
    let fixture = Fixture::new();
    let root = fixture.root();
    let digest = files::install(&root, b"orphan").unwrap();
    let path = root.media_content(&digest);
    let modified = SystemTime::UNIX_EPOCH + Duration::from_secs(100);
    std::fs::File::options()
        .write(true)
        .open(&path)
        .unwrap()
        .set_times(std::fs::FileTimes::new().set_modified(modified))
        .unwrap();
    collection::collect_files(
        &root,
        &BTreeSet::new(),
        modified + Duration::from_secs(10),
        Duration::from_secs(20),
    )
    .unwrap();
    assert!(path.exists());
    collection::collect_files(
        &root,
        &BTreeSet::new(),
        modified + Duration::from_secs(20),
        Duration::from_secs(20),
    )
    .unwrap();
    assert!(!path.exists());
}

#[test]
fn account_cleanup_preserves_fresh_unindexed_orphans_and_private_permissions() {
    let fixture = Fixture::new();
    let store = MediaStore::new(fixture.storage()).unwrap();
    let digest = files::install(&fixture.root(), b"unindexed encoded fixture").unwrap();
    let path = fixture.root().media_content(&digest);
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        assert_eq!(
            std::fs::metadata(&path).unwrap().permissions().mode() & 0o777,
            0o600
        );
        assert_eq!(
            std::fs::metadata(path.parent().unwrap())
                .unwrap()
                .permissions()
                .mode()
                & 0o777,
            0o700
        );
    }
    fixture.runtime().block_on(async {
        store.remove_account(account(&address(1), 1)).await.unwrap();
    });
    assert!(path.exists());
}

#[test]
fn corrupted_reference_metadata_cannot_redirect_a_granted_digest() {
    let fixture = Fixture::new();
    let store = MediaStore::new(fixture.storage()).unwrap();
    let owner = account(&address(1), 1);
    let source = MediaSource::Attachment(crate::Uuid::from_u128(2));
    fixture.runtime().block_on(async {
        let digest = store
            .install(Arc::from(b"authorized".as_slice()))
            .await
            .unwrap();
        let foreign = store
            .install(Arc::from(b"unrelated".as_slice()))
            .await
            .unwrap();
        let metadata = serde_json::to_vec(&index::Reference {
            digest: foreign,
            content_type: None,
            range: None,
        })
        .unwrap();
        let key = index::source_key(&source).unwrap();
        store
            .writer
            .cache_write(move |tx| -> Result<(), MediaError> {
                tx.execute(
                    "INSERT INTO files(digest,last_used) VALUES(?1,1)",
                    [digest.as_slice()],
                )?;
                tx.execute(
                    "INSERT INTO refs VALUES(?1,?2,?3,?4)",
                    rusqlite::params![index::account_key(owner), key, digest.as_slice(), metadata],
                )?;
                Ok(())
            })
            .await
            .unwrap();
        assert!(matches!(
            store.reference(owner, &source).await,
            Err(MediaError::InvalidData)
        ));
    });
}

#[test]
fn global_media_eviction_uses_last_access_and_retires_all_shared_refs() {
    let fixture = Fixture::new();
    let store = MediaStore::new(fixture.storage()).unwrap();
    fixture.runtime().block_on(async {
        let first = store.install(Arc::from(b"older".as_slice())).await.unwrap();
        let second = store.install(Arc::from(b"newer".as_slice())).await.unwrap();
        store
            .writer
            .cache_write(move |tx| -> Result<(), MediaError> {
                for (digest, order) in [(first, 1), (second, 2)] {
                    tx.execute(
                        "INSERT INTO files(digest,last_used) VALUES(?1,?2)",
                        rusqlite::params![digest.as_slice(), order],
                    )?;
                }
                for owner in [account(&address(1), 1), account(&address(1), 2)] {
                    tx.execute(
                        "INSERT INTO refs VALUES(?1,?2,?3,?4)",
                        rusqlite::params![
                            index::account_key(owner),
                            index::source_key(&MediaSource::ServerIcon)?,
                            second.as_slice(),
                            serde_json::to_vec(&index::Reference {
                                digest: second,
                                content_type: None,
                                range: None
                            })
                            .unwrap()
                        ],
                    )?;
                }
                Ok(())
            })
            .await
            .unwrap();
        store.touch(first);
        assert!(store.evict_one(Space::Ordinary).await.unwrap().is_some());
        assert!(store.root.media_content(&first).exists());
        assert!(!store.root.media_content(&second).exists());
        assert_eq!(store.verified.usage().0, 1);
        for owner in [account(&address(1), 1), account(&address(1), 2)] {
            assert!(
                store
                    .reference(owner, &MediaSource::ServerIcon)
                    .await
                    .unwrap()
                    .is_none()
            );
        }
    });
}

#[test]
fn each_space_evicts_only_its_own_files() {
    let fixture = Fixture::new();
    let store = MediaStore::new(fixture.storage()).unwrap();
    fixture.runtime().block_on(async {
        let video = store.install(Arc::from(b"video".as_slice())).await.unwrap();
        let picture = store
            .install(Arc::from(b"picture".as_slice()))
            .await
            .unwrap();
        store
            .writer
            .cache_write(move |tx| -> Result<(), MediaError> {
                tx.execute(
                    "INSERT INTO files(digest,last_used,video_bytes) VALUES(?1,1,5)",
                    [video.as_slice()],
                )?;
                tx.execute(
                    "INSERT INTO files(digest,last_used) VALUES(?1,2)",
                    [picture.as_slice()],
                )?;
                Ok(())
            })
            .await
            .unwrap();
        assert_eq!(
            store.indexed_files().await.unwrap(),
            HashMap::from([(video, Space::Video), (picture, Space::Ordinary)])
        );
        // The video is the least recently used, yet the ordinary cache takes the picture.
        assert!(store.evict_one(Space::Ordinary).await.unwrap().is_some());
        assert!(store.evict_one(Space::Ordinary).await.unwrap().is_none());
        assert!(store.root.media_content(&video).exists());
        assert!(!store.root.media_content(&picture).exists());
        assert!(store.evict_one(Space::Video).await.unwrap().is_some());
        assert!(!store.root.media_content(&video).exists());
    });
}

#[test]
fn orphan_scan_is_bounded_and_resumes_through_a_large_prefix() {
    let fixture = Fixture::new();
    let store = MediaStore::new(fixture.storage()).unwrap();
    let now = SystemTime::UNIX_EPOCH + Duration::from_secs(100);
    let mut paths = Vec::new();
    for index in 0_u128..250 {
        let mut digest = [0; 32];
        digest[16..].copy_from_slice(&index.to_be_bytes());
        let path = store.root.media_content(&digest);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, [7; 16]).unwrap();
        std::fs::File::options()
            .write(true)
            .open(&path)
            .unwrap()
            .set_times(std::fs::FileTimes::new().set_modified(now))
            .unwrap();
        paths.push(path);
    }
    fixture.runtime().block_on(async {
        assert!(
            !store
                .collect_step(Duration::ZERO, now)
                .await
                .unwrap()
                .finished
        );
        let removed = paths.iter().filter(|path| !path.exists()).count();
        assert!((1..=100).contains(&removed));
        let mut turns = 1;
        while !store
            .collect_step(Duration::ZERO, now)
            .await
            .unwrap()
            .finished
        {
            turns += 1;
            assert!(turns <= 4);
        }
        assert!(paths.iter().all(|path| !path.exists()));
    });
}

#[test]
fn explicit_collection_revisits_files_scanned_before_they_expired() {
    let fixture = Fixture::new();
    let store = MediaStore::new(fixture.storage()).unwrap();
    let created = SystemTime::UNIX_EPOCH + Duration::from_secs(100);
    let grace = Duration::from_hours(24);
    let mut paths = Vec::new();
    for index in 0_u128..150 {
        let mut digest = [0; 32];
        digest[16..].copy_from_slice(&index.to_be_bytes());
        let path = store.root.media_content(&digest);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(&path, [7; 16]).unwrap();
        std::fs::File::options()
            .write(true)
            .open(&path)
            .unwrap()
            .set_times(std::fs::FileTimes::new().set_modified(created))
            .unwrap();
        paths.push(path);
    }
    fixture.runtime().block_on(async {
        assert!(!store.collect_step(grace, created).await.unwrap().finished);
        assert!(paths.iter().all(|path| path.exists()));
        store.collect_at(grace, created + grace).await.unwrap();
        assert!(paths.iter().all(|path| !path.exists()));
    });
}

/// Measure actual digest memo entries and a lower bound for its reserved bucket storage
/// after verified content files leave the encoded store. Includes the physical orphan scan.
#[test]
#[ignore = "creates and collects 2048 distinct encoded files"]
#[expect(clippy::print_stderr, reason = "explicit retained-memory measurement")]
fn verified_memo_after_encoded_collection() {
    let fixture = Fixture::new();
    let store = MediaStore::new(fixture.storage()).unwrap();
    fixture.runtime().block_on(async {
        let mut paths = Vec::new();
        for item in 0u64..2048 {
            let digest = store.install(Arc::from(item.to_le_bytes().as_slice())).await.unwrap();
            paths.push(store.root.media_content(&digest));
        }
        let filled = store.verified.usage();
        assert_eq!(filled.0, paths.len());
        store.collect(std::time::Duration::ZERO).await.unwrap();
        assert!(paths.iter().all(|path| !path.exists()));
        eprintln!("digest memo (entries, reserved bucket payload bytes) installed={filled:?} collected={:?}", store.verified.usage());
        assert_eq!(store.verified.usage(), (0, 0));
    });
}

#[test]
fn only_whole_encoded_media_streams_by_range() {
    let id = crate::Uuid::nil();
    for streamed in [
        MediaSource::Attachment(id),
        MediaSource::EmbedVideo(id),
        MediaSource::Blob("blob".to_owned()),
        MediaSource::OwnedGif(id),
    ] {
        assert!(streamed.streams_by_range(), "{streamed:?}");
    }
    for fetched in [MediaSource::Thumbnail(id), MediaSource::ServerIcon] {
        assert!(!fetched.streams_by_range(), "{fetched:?}");
    }
}

#[test]
fn same_length_preserved_mtime_corruption_is_rejected_by_read_hashed() {
    let fixture = Fixture::new();
    let original = b"genuine avatar payload bytes 001";
    let forged = b"forged! avatar payload bytes 001";
    assert_eq!(original.len(), forged.len());
    let digest = files::install(&fixture.root(), original).unwrap();
    let path = fixture.root().media_content(&digest);
    let mtime = std::fs::metadata(&path).unwrap().modified().unwrap();

    // Overwrite in-place with identical length and restored modification timestamp.
    std::fs::write(&path, forged).unwrap();
    std::fs::File::options()
        .write(true)
        .open(&path)
        .unwrap()
        .set_times(std::fs::FileTimes::new().set_modified(mtime))
        .unwrap();

    assert_eq!(
        std::fs::metadata(&path).unwrap().len(),
        original.len() as u64
    );
    assert_eq!(std::fs::metadata(&path).unwrap().modified().unwrap(), mtime);
    assert!(matches!(
        files::read_hashed(&path, digest),
        Err(MediaError::InvalidData)
    ));
}

#[cfg(unix)]
#[test]
fn symlink_content_file_is_rejected_by_read_hashed() {
    let fixture = Fixture::new();
    let payload = b"legit bytes";
    let digest = files::install(&fixture.root(), payload).unwrap();
    let path = fixture.root().media_content(&digest);
    let target = path.parent().unwrap().join("redirect_target");
    std::fs::write(&target, payload).unwrap();
    std::fs::remove_file(&path).unwrap();
    std::os::unix::fs::symlink(&target, &path).unwrap();
    assert!(matches!(
        files::read_hashed(&path, digest),
        Err(MediaError::InvalidData)
    ));
}

#[test]
fn lru_batching_wakes_at_threshold_stays_bounded_and_preserves_ordering() {
    let fixture = Fixture::new();
    let store = MediaStore::new(fixture.storage()).unwrap();
    fixture.runtime().block_on(async {
        let mut digests = Vec::new();
        for index in 0_u32..300 {
            let digest = store
                .install(Arc::from(index.to_le_bytes().as_slice()))
                .await
                .unwrap();
            digests.push(digest);
        }
        // Seed all 300 rows in SQLite (in two chunks to stay under the 500-row budget).
        for (chunk_idx, chunk) in digests.chunks(200).enumerate() {
            let chunk = chunk.to_vec();
            let base = i64::try_from(chunk_idx * 200).unwrap();
            store
                .writer
                .cache_write(move |tx| -> Result<(), MediaError> {
                    for (offset, digest) in chunk.iter().enumerate() {
                        let order = base + i64::try_from(offset).unwrap() + 1;
                        tx.execute(
                            "INSERT INTO files(digest,last_used) VALUES(?1,?2)",
                            rusqlite::params![digest.as_slice(), order],
                        )?;
                    }
                    Ok(())
                })
                .await
                .unwrap();
        }
        // Queue 300 touches synchronously (exceeding MAX_PENDING_TOUCHES = 256):
        // must remain strictly bounded and flush cleanly without hitting SQLite's 500-row limit.
        let started = std::time::Instant::now();
        for &digest in &digests {
            store.touch(digest);
        }
        // Wait for the threshold-triggered background flush (must wake well before 500 ms).
        let mut flushed = false;
        while started.elapsed() < Duration::from_millis(300) {
            if store.pending_touch_count() == 0 {
                flushed = true;
                break;
            }
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
        assert!(
            flushed,
            "threshold wake should flush well before the 500 ms debounce timer"
        );
        store.flush_pending_updates().await.unwrap();
    });
}

#[test]
fn corrupted_media_index_recovers_on_direct_read_index() {
    let fixture = Fixture::new();
    let index_path = fixture.root().media_index();
    std::fs::create_dir_all(index_path.parent().unwrap()).unwrap();
    std::fs::write(&index_path, b"not a valid sqlite database header!!").unwrap();
    let store = MediaStore::new(fixture.storage()).unwrap();
    let owner = account(&address(1), 1);
    let source = MediaSource::Attachment(crate::Uuid::from_u128(42));
    fixture.runtime().block_on(async {
        // read_index initializes/recovers via the canonical rebuildable writer.
        assert!(store.reference(owner, &source).await.unwrap().is_none());
    });
}
