//! The video space: a finished stream is kept only when it fits the space, older kept videos
//! make room for a newer one, a smaller space or turning it off evicts at once, and a kept video
//! too large to read whole stays kept (an ordinary file past that size is damaged). After a
//! restart, a kept video unchanged since its check is read without hashing it, and a rewritten
//! one is hashed and fetched again. That each space evicts only its own files, and that a
//! stream may be larger than an attachment, are unit tests.

use super::stream::{kept, partial_files, read_all, serve, video};
use super::*;

const MIB: usize = 1024 * 1024;

/// Reads attachment `id` through as a stream, checking every byte, then drops the stream.
async fn watch(f: &Fixture, session: &Session, id: Uuid, length: usize) -> Result<MediaSource> {
    serve(f, session, id, video(length), true).await?;
    let source = MediaSource::Attachment(id);
    rewatch(session, &source, length).await?;
    Ok(source)
}

/// Reads `source` through again, from wherever it is.
async fn rewatch(session: &Session, source: &MediaSource, length: usize) -> Result {
    let stream = session.media().stream(source.clone()).await?.value;
    assert_eq!(
        read_all(&stream, 256 * 1024).await?,
        video(length),
        "it plays"
    );
    Ok(())
}

/// Whether this account stops holding `source` within two seconds: eviction and removing a
/// partial file both finish after the stream that caused them.
async fn lets_go(session: &Session, source: &MediaSource) -> bool {
    for _ in 0..200 {
        if session.media().cached(source.clone()).await.is_err() {
            return true;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    false
}

#[test]
fn a_finished_stream_larger_than_the_space_plays_but_is_not_kept() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _) = accounts(&f).await?;
        f.client().handle().set_video_space(MIB as u64).await?;
        let source = watch(&f, &session, Uuid::from_u128(3100), 3 * MIB).await?;
        let mut left = partial_files(&f)?;
        for _ in 0..200 {
            if left == 0 {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
            left = partial_files(&f)?;
        }
        assert_eq!(left, 0, "its partial file went with the stream");
        assert!(matches!(
            session.media().cached(source).await,
            Err(MediaError::Unavailable)
        ));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_newer_kept_video_pushes_out_the_least_recently_used_one() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _) = accounts(&f).await?;
        f.client().handle().set_video_space(5 * MIB as u64).await?;
        let older = watch(&f, &session, Uuid::from_u128(3101), 3 * MIB).await?;
        kept(&session, &older).await?;
        // Another length, so other bytes: the same bytes would share the older one's file.
        let newer = watch(&f, &session, Uuid::from_u128(3102), 3 * MIB + 1).await?;
        kept(&session, &newer).await?;
        assert!(lets_go(&session, &older).await, "the older video made room");
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_kept_video_watched_again_outlasts_one_watched_longer_ago() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _) = accounts(&f).await?;
        f.client().handle().set_video_space(7 * MIB as u64).await?;
        let first = watch(&f, &session, Uuid::from_u128(3106), 3 * MIB).await?;
        kept(&session, &first).await?;
        // Lengths differ so the bytes do: equal bytes would share one file.
        let second = watch(&f, &session, Uuid::from_u128(3107), 3 * MIB + 1).await?;
        kept(&session, &second).await?;
        rewatch(&session, &first, 3 * MIB).await?;
        let third = watch(&f, &session, Uuid::from_u128(3108), 3 * MIB + 2).await?;
        kept(&session, &third).await?;
        assert!(
            lets_go(&session, &second).await,
            "watched longest ago, it made room"
        );
        assert!(
            session.media().cached(first).await.is_ok(),
            "watched again, it stayed"
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn turning_the_space_off_evicts_kept_videos_at_once() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _) = accounts(&f).await?;
        let source = watch(&f, &session, Uuid::from_u128(3103), 2 * MIB).await?;
        kept(&session, &source).await?;
        f.client().handle().set_video_space(0).await?;
        // The setter returns once the trim is done: nothing to wait for.
        assert!(matches!(
            session.media().cached(source).await,
            Err(MediaError::Unavailable)
        ));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_kept_video_too_large_to_read_whole_stays_kept() -> Result {
    use sha2::Digest;
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _) = accounts(&f).await?;
        let length = 2 * MIB;
        let source = watch(&f, &session, Uuid::from_u128(3109), length).await?;
        kept(&session, &source).await?;
        // A kept video past the size a whole read takes: the file grows (sparsely) past it.
        let digest: [u8; 32] = sha2::Sha256::digest(video(length)).into();
        let path = papo_sdk::DataRoot::new(f.profile.path()).media_content(&digest);
        std::fs::OpenOptions::new()
            .write(true)
            .open(&path)?
            .set_len(papo_sdk::MAX_ATTACHMENT_BYTES + 1)?;
        assert!(matches!(
            session.media().fetch(source.clone()).await,
            Err(MediaError::TooLarge)
        ));
        assert!(
            matches!(
                session.media().cached(source).await,
                Err(MediaError::TooLarge)
            ),
            "still held: a whole read refused it, nothing found it damaged"
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

/// The path of the kept file of the `length`-byte sample video.
fn kept_file(f: &Fixture, length: usize) -> std::path::PathBuf {
    use sha2::Digest;
    let digest: [u8; 32] = sha2::Sha256::digest(video(length)).into();
    papo_sdk::DataRoot::new(f.profile.path()).media_content(&digest)
}

/// Changes one byte of the file at `path`, keeping its length; its modification time goes back
/// to what it was when `keep_time`.
fn change_a_byte(path: &std::path::Path, keep_time: bool) -> Result {
    let modified = std::fs::metadata(path)?.modified()?;
    let mut bytes = std::fs::read(path)?;
    bytes[7] ^= 0xff;
    std::fs::write(path, &bytes)?;
    if keep_time {
        std::fs::File::options()
            .write(true)
            .open(path)?
            .set_modified(modified)?;
    }
    Ok(())
}

#[test]
fn a_kept_video_unchanged_since_its_check_is_not_hashed_again_after_a_restart() -> Result {
    let mut f = Fixture::new(Config::default())?;
    let length = 2 * MIB;
    let (account, source) = f.run(async {
        let (session, _) = accounts(&f).await?;
        let source = watch(&f, &session, Uuid::from_u128(3110), length).await?;
        kept(&session, &source).await?;
        Ok::<_, Box<dyn std::error::Error>>((session.account(), source))
    })??;
    f.reopen()?;
    // The same length and time: the instance checked before, so it is trusted as it is (the
    // changed byte shows that nothing hashed it).
    change_a_byte(&kept_file(&f, length), true)?;
    f.run(async {
        let session = f.client().handle().session(account)?;
        let stream = session.media().stream(source.clone()).await?.value;
        let read = read_all(&stream, 256 * 1024).await?;
        assert!(read != video(length), "read in place, unhashed");
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_kept_video_rewritten_since_its_check_is_hashed_and_fetched_again() -> Result {
    let mut f = Fixture::new(Config::default())?;
    let length = 2 * MIB;
    let (account, source) = f.run(async {
        let (session, _) = accounts(&f).await?;
        let source = watch(&f, &session, Uuid::from_u128(3111), length).await?;
        kept(&session, &source).await?;
        Ok::<_, Box<dyn std::error::Error>>((session.account(), source))
    })??;
    f.reopen()?;
    change_a_byte(&kept_file(&f, length), false)?;
    f.run(async {
        let session = f.client().handle().session(account)?;
        rewatch(&session, &source, length).await?;
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn an_ordinary_file_grown_past_a_whole_read_is_damaged_and_fetched_again() -> Result {
    use sha2::Digest;
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, _) = accounts(&f).await?;
        let id = Uuid::from_u128(3112);
        let bytes = video(64 * 1024);
        serve(&f, &session, id, bytes.clone(), true).await?;
        let source = MediaSource::Attachment(id);
        session.media().fetch(source.clone()).await?;
        let digest: [u8; 32] = sha2::Sha256::digest(&bytes).into();
        let path = papo_sdk::DataRoot::new(f.profile.path()).media_content(&digest);
        std::fs::OpenOptions::new()
            .write(true)
            .open(&path)?
            .set_len(papo_sdk::MAX_ATTACHMENT_BYTES + 1)?;
        // Written within the limit, a file past it is damaged: dropped and fetched again.
        assert_eq!(
            session.media().fetch(source).await?.value.bytes.to_vec(),
            bytes
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}
