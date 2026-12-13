//! The video space: a finished stream is kept only when it fits the space, older kept videos
//! make room for a newer one, and a smaller space or turning it off evicts at once. That each
//! space evicts only its own files, and that a stream may be larger than an attachment, are unit
//! tests.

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
