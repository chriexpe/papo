//! Stored drafts whose staged files are no longer in the account's folder: what comes back, and
//! that the channel can still be written in. One whose files only cannot be read now is kept.

use super::*;
use papo_sdk::DataRoot;
use std::path::PathBuf;

const LOST: &str = "lost.bin";
const KEPT: &str = "kept.bin";

fn files_folder(f: &Fixture, session: &Session) -> PathBuf {
    DataRoot::new(f.profile.path()).outgoing_files(session.account())
}

/// Stores a draft that has a text and two files.
async fn store_draft(session: &Session, channel: Uuid) -> Result {
    let body = DraftBody {
        message: OutgoingMessage {
            content: "half written".into(),
            attachments: vec![
                OutgoingAttachment::from_bytes(LOST, vec![4, 5, 6, 7]),
                OutgoingAttachment::from_bytes(KEPT, vec![1, 2, 3]),
            ],
            ..Default::default()
        },
        ..Default::default()
    };
    let composer = session.outgoing().composer(channel);
    composer.save(1, body, UnixMicros(1)).await?;
    Ok(())
}

/// Deletes the first file of the stored draft from the account's folder.
async fn lose_a_file(f: &Fixture, session: &Session, channel: Uuid) -> Result {
    let draft = session.outgoing().draft(channel).await?.ok_or("no draft")?;
    let staged = draft.body.message.attachments[0]
        .staged()
        .ok_or("the file is not staged")?;
    std::fs::remove_file(files_folder(f, session).join(staged.digest_hex()))?;
    Ok(())
}

/// The name of each file of `message`, and whether it is gone.
fn files(message: &OutgoingMessage) -> Vec<(&str, bool)> {
    message
        .attachments
        .iter()
        .map(|file| (file.filename.as_str(), file.is_released()))
        .collect()
}

fn text(content: &str) -> OutgoingMessage {
    OutgoingMessage {
        content: content.into(),
        ..Default::default()
    }
}

#[test]
fn a_draft_comes_back_naming_the_file_that_is_gone_and_goes_out_without_it() -> Result {
    let mut f = Fixture::new(Config::default())?;
    let (account, channel) = f.run(async {
        let (session, channel) = signed_in(&f).await?;
        store_draft(&session, channel).await?;
        lose_a_file(&f, &session, channel).await?;
        Ok::<_, Box<dyn std::error::Error>>((session.account(), channel))
    })??;
    f.reopen()?;
    f.run(async {
        let session = f.client().handle().session(account)?;
        let composer = session.outgoing().composer(channel);
        let mut message = composer.load().await?.ok_or("no draft")?.body.message;
        assert_eq!(message.content, "half written");
        assert_eq!(files(&message), [(LOST, true), (KEPT, false)]);

        message.attachments.retain(|file| !file.is_released());
        let body = DraftBody {
            message: message.clone(),
            ..Default::default()
        };
        composer.save(1, body, UnixMicros(2)).await?;
        let saved = composer.load().await?.ok_or("no draft")?.body.message;
        assert_eq!(files(&saved), [(KEPT, false)]);

        composer.send(2, id(1), message, UnixMicros(3)).await?;
        let sent = state(&session, id(1), OperationState::Sent).await?;
        let sent = sent.message.as_ref().ok_or("no receipt")?;
        assert_eq!(sent.attachments.as_ref().map(Vec::len), Some(1));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_draft_comes_back_when_the_whole_folder_of_files_is_gone() -> Result {
    let mut f = Fixture::new(Config::default())?;
    let (account, channel) = f.run(async {
        let (session, channel) = signed_in(&f).await?;
        store_draft(&session, channel).await?;
        std::fs::remove_dir_all(files_folder(&f, &session))?;
        Ok::<_, Box<dyn std::error::Error>>((session.account(), channel))
    })??;
    f.reopen()?;
    f.run(async {
        let session = f.client().handle().session(account)?;
        let composer = session.outgoing().composer(channel);
        let message = composer.load().await?.ok_or("no draft")?.body.message;
        assert_eq!(message.content, "half written");
        assert_eq!(files(&message), [(LOST, true), (KEPT, true)]);

        let mut body = DraftBody {
            message: text("with a new file"),
            ..Default::default()
        };
        body.message.attachments = vec![OutgoingAttachment::from_bytes("new.bin", vec![8])];
        composer.save(1, body, UnixMicros(2)).await?;
        let saved = composer.load().await?.ok_or("no draft")?.body.message;
        assert_eq!(files(&saved), [("new.bin", false)]);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn an_editor_that_did_not_read_the_draft_can_save_or_send_over_its_lost_file() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, channel) = signed_in(&f).await?;
        store_draft(&session, channel).await?;
        lose_a_file(&f, &session, channel).await?;
        let saving = session.outgoing().composer(channel);
        let body = DraftBody {
            message: text("written anew"),
            ..Default::default()
        };
        saving.save(1, body, UnixMicros(2)).await?;
        let saved = saving.load().await?.ok_or("no draft")?.body.message;
        assert_eq!(saved.content, "written anew");

        store_draft(&session, channel).await?;
        lose_a_file(&f, &session, channel).await?;
        let sending = session.outgoing().composer(channel);
        sending.send(1, id(1), text("sent"), UnixMicros(3)).await?;
        state(&session, id(1), OperationState::Sent).await?;
        let left = sending.load().await?.ok_or("no draft")?.body.message;
        assert!(left.content.is_empty() && left.attachments.is_empty());
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

#[test]
fn a_draft_is_never_sent_as_it_is_without_the_file_that_is_gone() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, channel) = signed_in(&f).await?;
        store_draft(&session, channel).await?;
        lose_a_file(&f, &session, channel).await?;
        let queue = session.outgoing();
        let draft = queue.draft(channel).await?.ok_or("no draft")?;
        assert!(matches!(
            queue
                .enqueue_draft(channel, id(1), draft.revision, UnixMicros(2))
                .await,
            Err(OutgoingError::InvalidInput)
        ));
        assert!(queue.subscribe().await?.borrow().operations.is_empty());
        let kept = queue.draft(channel).await?.ok_or("no draft")?;
        assert_eq!(kept.revision, draft.revision);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}

/// Nothing says that the files are gone, so the draft must still be there once they can be read.
#[cfg(unix)]
#[test]
fn a_draft_whose_files_cannot_be_read_now_is_not_written_over_unread() -> Result {
    let f = Fixture::new(Config::default())?;
    f.run(async {
        let (session, channel) = signed_in(&f).await?;
        store_draft(&session, channel).await?;
        let folder = f.profile.path().join("outgoing");
        let aside = f.profile.path().join("aside");
        std::fs::rename(&folder, &aside)?;
        std::fs::write(&folder, [])?;

        let composer = session.outgoing().composer(channel);
        assert!(composer.load().await.is_err());
        let body = DraftBody {
            message: text("written anew"),
            ..Default::default()
        };
        assert!(composer.save(1, body, UnixMicros(2)).await.is_err());
        let sent = composer.send(2, id(1), text("sent"), UnixMicros(3)).await;
        assert!(sent.is_err());

        std::fs::remove_file(&folder)?;
        std::fs::rename(&aside, &folder)?;
        let message = composer.load().await?.ok_or("no draft")?.body.message;
        assert_eq!(message.content, "half written");
        assert_eq!(files(&message), [(LOST, false), (KEPT, false)]);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}
