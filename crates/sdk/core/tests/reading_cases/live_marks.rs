//! Live `read_state`: another device's read reaches this session without a reconnect; an
//! older or unusable report changes nothing and keeps the connection.

use super::{CHANNEL, channel, config, history, id, reading, report, signed_in};
use crate::fixture::{Fixture, Result};
use papo_api::gateway::{Event, KnownEvent, ReadState as WireReadState, ReadStateEvent};
use papo_sdk::{ConnectionState, Session, UnreadCount};

/// Sends `read_state` for `message_id` to the session's account and waits until the session
/// has applied it (the live stream carries an event only after its owners ran).
async fn deliver(
    fixture: &Fixture,
    session: &Session,
    message_id: &str,
    created_at: &str,
) -> Result {
    let mut events = session.subscribe_events();
    let read = WireReadState {
        channel_id: CHANNEL.into(),
        message_id: message_id.into(),
        message_created_at: created_at.into(),
        last_read_at: "2026-02-01T00:00:00Z".into(),
    };
    fixture
        .server()
        .emit_user_event(
            &session.account().user().to_string(),
            KnownEvent::ReadState(Box::new(ReadStateEvent { reads: vec![read] })),
        )
        .await?;
    loop {
        if let Event::Known(KnownEvent::ReadState(_)) = events.next().await?.value {
            return Ok(());
        }
    }
}

#[test]
fn another_devices_read_reaches_this_session_without_a_reconnect() -> Result {
    let fixture = Fixture::new(config())?;
    fixture.run(async {
        let session = signed_in(&fixture).await?;
        let connected = *session.subscribe_connection().borrow();
        let snapshot = history(&session).await?;
        let mut changes = session.subscribe_reading();
        reading(&mut changes, |state| {
            state.unread_count == UnreadCount::Exact(10)
        })
        .await?;
        assert!(
            fixture
                .server()
                .announce_read_mark(
                    &session.account().user().to_string(),
                    CHANNEL,
                    &id(&snapshot, 9).to_string(),
                    "2026-02-01T00:00:00Z",
                )
                .await?
        );
        let state = reading(&mut changes, |state| {
            state.unread_count == UnreadCount::Exact(0)
        })
        .await?;
        assert_eq!(state.uploaded_point.unwrap().message_id, id(&snapshot, 9));
        assert_eq!(state.local_point, None);
        assert_eq!(fixture.server().read_request_counts().await.uploads, 0);
        // Badges, which both clients draw, follow the reading state they observe.
        let mut badges = session.subscribe_badges();
        loop {
            let read = badges
                .borrow_and_update()
                .channels
                .get(&channel())
                .is_some_and(|badge| badge.has_unread == Some(false));
            if read {
                break;
            }
            badges.changed().await?;
        }
        // The same connection, never a reconnect.
        assert_eq!(*session.subscribe_connection().borrow(), connected);
        assert_eq!(connected.state, ConnectionState::Online);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn an_older_or_unusable_read_report_changes_nothing() -> Result {
    let fixture = Fixture::new(config())?;
    fixture.run(async {
        let session = signed_in(&fixture).await?;
        let connected = *session.subscribe_connection().borrow();
        let snapshot = history(&session).await?;
        let created_at = |index: usize| snapshot.messages[index].created_at.clone().unwrap();
        deliver(
            &fixture,
            &session,
            &id(&snapshot, 6).to_string(),
            &created_at(6),
        )
        .await?;
        let read = session.reading_state(channel()).unwrap();
        assert_eq!(read.uploaded_point.unwrap().message_id, id(&snapshot, 6));
        assert_eq!(read.unread_count, UnreadCount::Exact(3));

        // Older than what the account knows: the backend never reports one, but order holds.
        deliver(
            &fixture,
            &session,
            &id(&snapshot, 2).to_string(),
            &created_at(2),
        )
        .await?;
        // A timestamp history cannot order by, and an ID that names no message.
        deliver(
            &fixture,
            &session,
            &id(&snapshot, 9).to_string(),
            "2026-01-01T00:00:00.123459001Z",
        )
        .await?;
        deliver(&fixture, &session, "not-a-uuid", &created_at(9)).await?;

        assert_eq!(session.reading_state(channel()).unwrap(), read);
        // The same connection, never a reconnect.
        assert_eq!(*session.subscribe_connection().borrow(), connected);
        assert_eq!(connected.state, ConnectionState::Online);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn a_live_read_during_an_upload_readback_keeps_the_later_mark_the_readback_found() -> Result {
    let fixture = Fixture::new(config())?;
    fixture.run(async {
        let session = signed_in(&fixture).await?;
        let user = session.account().user().to_string();
        let snapshot = history(&session).await?;
        let mut changes = session.subscribe_reading();
        // The upload's readback is held before the server reads its channels.
        let mut readback = fixture
            .server()
            .hold_next_request("GET", "/channels")
            .await?;
        report(&session, &snapshot, 4).await?;
        readback.wait_started().await?;
        // Meanwhile another device reads to 6 with a live `read_state`, then to 9 silently.
        let at = "2026-02-01T00:00:00Z";
        let server = fixture.server();
        assert!(
            server
                .announce_read_mark(&user, CHANNEL, &id(&snapshot, 6).to_string(), at)
                .await?
        );
        reading(&mut changes, |state| {
            state
                .uploaded_point
                .is_some_and(|point| point.message_id == id(&snapshot, 6))
        })
        .await?;
        assert!(
            server
                .advance_read_mark(&user, CHANNEL, &id(&snapshot, 9).to_string(), at)
                .await?
        );
        readback.release();
        // The live mark only advanced the upload's evidence: the readback's later mark stands.
        let state = reading(&mut changes, |state| {
            state
                .uploaded_point
                .is_some_and(|point| point.message_id == id(&snapshot, 9))
        })
        .await?;
        assert_eq!(
            state.local_point.map(|point| point.message_id),
            Some(id(&snapshot, 4))
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}
