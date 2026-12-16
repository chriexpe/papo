//! The reply bar's @ choice reaches the backend with the reply alone, and history keeps what
//! the backend stored.

use super::{id, signed_in, state};
use crate::fixture::{Fixture, Result};
use papo_api::HistoryQuery;
use papo_sdk::{MessageTarget, OperationKind, OperationState, OutgoingMessage, UnixMicros};
use papo_test_server::Config;

#[test]
fn a_quiet_reply_is_sent_and_kept_quiet_and_a_message_that_replies_to_nothing_says_nothing()
-> Result {
    let f = Fixture::new(Config::default())?;
    let (session, channel) = f.run(signed_in(&f))??;
    f.run(async {
        let queue = session.outgoing();
        let send = |local, message| {
            let queue = queue.clone();
            async move {
                queue
                    .enqueue(
                        channel,
                        local,
                        OperationKind::Message(message),
                        UnixMicros(0),
                    )
                    .await
            }
        };
        send(
            id(1),
            OutgoingMessage {
                content: "original".into(),
                notify_reply: Some(false),
                ..Default::default()
            },
        )
        .await?;
        let original = state(&session, id(1), OperationState::Sent).await?;
        let upload = f.server().take_received_upload().await.ok_or("no upload")?;
        assert_eq!(upload.fields.get("notify_reply"), None);

        let target = MessageTarget::Remote(original.message_id.ok_or("no server id")?);
        send(
            id(2),
            OutgoingMessage {
                content: "quiet".into(),
                reply_to: Some(target),
                notify_reply: Some(false),
                ..Default::default()
            },
        )
        .await?;
        let quiet = state(&session, id(2), OperationState::Sent).await?;
        let upload = f.server().take_received_upload().await.ok_or("no upload")?;
        assert_eq!(
            upload.fields.get("notify_reply").map(String::as_str),
            Some("false")
        );
        assert_eq!(quiet.message.as_ref().unwrap().notify_reply, Some(false));

        send(
            id(3),
            OutgoingMessage {
                content: "default".into(),
                reply_to: Some(target),
                ..Default::default()
            },
        )
        .await?;
        state(&session, id(3), OperationState::Sent).await?;
        let upload = f.server().take_received_upload().await.ok_or("no upload")?;
        assert_eq!(upload.fields.get("notify_reply"), None);

        let history = session.history(channel).await?;
        history
            .page(HistoryQuery {
                limit: Some(10),
                ..HistoryQuery::default()
            })
            .await?;
        let held = history.subscribe().await?.snapshot;
        let stored = |content: &str| {
            held.messages
                .iter()
                .find(|message| message.content.as_deref() == Some(content))
                .and_then(|message| message.notify_reply)
        };
        assert_eq!(stored("quiet"), Some(false));
        // Left to the account, which pings by default.
        assert_eq!(stored("default"), Some(true));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    f.finish()
}
