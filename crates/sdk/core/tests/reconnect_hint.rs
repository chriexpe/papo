//! A reconnect hint (the device woke, its network changed, the app came back) on an online
//! account checks its socket instead of replacing it: a healthy socket, and the call the server
//! ends with it, is kept; a silent one is replaced. Over TCP against the test server.

#![cfg(feature = "test-support")]

mod fixture;

use fixture::{Fixture, Result, login, register};
use papo_sdk::{ConnectionState, UnixMicros};
use papo_test_server::Config;
use std::time::Duration;

#[test]
fn a_hint_on_a_healthy_socket_checks_it_and_keeps_the_connection() -> Result {
    let fixture = Fixture::new(Config::default())?;
    fixture.run(async {
        let handle = fixture.client().handle();
        let server = handle
            .add_server(&fixture.server().base_url(), UnixMicros(0))
            .await?
            .id;
        let auth = handle.auth(server)?;
        register(&auth, "hint-healthy").await?;
        let session = login(&auth, "hint-healthy").await?;
        let generation = fixture::online(&session).await?;
        let mut round_trip = session.subscribe_round_trip();
        round_trip.borrow_and_update();
        handle.reconnect_account(session.account())?;
        // The check's heartbeat is answered: its round trip is published on the same socket,
        // long before the first scheduled heartbeat (25 s).
        tokio::time::timeout(Duration::from_secs(3), round_trip.changed()).await??;
        let measured = (*round_trip.borrow()).ok_or("no round trip")?;
        assert_eq!(measured.generation, generation);
        let status = *session.subscribe_connection().borrow();
        assert_eq!(
            (status.generation, status.state),
            (generation, ConnectionState::Online)
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn a_hint_on_a_silent_socket_replaces_it_within_seconds() -> Result {
    let fixture = Fixture::new(Config {
        ignore_heartbeats: true,
        ..Config::default()
    })?;
    fixture.run(async {
        let handle = fixture.client().handle();
        let server = handle
            .add_server(&fixture.server().base_url(), UnixMicros(0))
            .await?
            .id;
        let auth = handle.auth(server)?;
        register(&auth, "hint-silent").await?;
        let session = login(&auth, "hint-silent").await?;
        let generation = fixture::online(&session).await?;
        let mut connection = session.subscribe_connection();
        handle.reconnect_account(session.account())?;
        // Unanswered, the check ends the socket at its 5 s deadline, well before the scheduled
        // heartbeat's 25 s, and a new connection starts.
        let replaced = tokio::time::timeout(
            Duration::from_secs(10),
            fixture::wait_for(&mut connection, |status| status.generation > generation),
        )
        .await??;
        assert!(replaced.generation > generation);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}
