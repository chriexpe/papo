//! Exercises heartbeat deadlines using only in-memory duplex sockets and Tokio's virtual clock.

use super::*;
use futures_util::poll;
use tokio::io::DuplexStream;
use tokio_tungstenite::tungstenite::protocol::Role;

type Peer = WebSocketStream<DuplexStream>;

async fn pair() -> (Gateway<DuplexStream>, Peer) {
    let (client, server) = tokio::io::duplex(4096);
    let (client, server) = tokio::join!(
        WebSocketStream::from_raw_socket(client, Role::Client, None),
        WebSocketStream::from_raw_socket(server, Role::Server, None),
    );
    (Gateway::from_socket(client), server)
}

#[tokio::test(start_paused = true)]
async fn first_heartbeat_waits_25_seconds_and_missing_ack_ends_at_next_deadline() {
    let (mut gateway, mut peer) = pair().await;
    let mut next = Box::pin(gateway.next());
    assert!(poll!(next.as_mut()).is_pending());
    tokio::time::advance(Duration::from_secs(24)).await;
    assert!(poll!(next.as_mut()).is_pending());
    assert!(poll!(peer.next()).is_pending());
    tokio::time::advance(Duration::from_secs(1)).await;
    assert!(poll!(next.as_mut()).is_pending());
    let frame = peer.next().await.unwrap().unwrap();
    assert!(matches!(frame, Message::Text(text) if text == r#"{"type":"heartbeat"}"#));
    tokio::time::advance(Duration::from_secs(24)).await;
    assert!(poll!(next.as_mut()).is_pending());
    assert!(poll!(peer.next()).is_pending());
    tokio::time::advance(Duration::from_secs(1)).await;
    assert!(matches!(next.await, Err(Error::HeartbeatTimeout)));
    assert!(gateway.next().await.unwrap().is_none());
    assert!(matches!(
        gateway.send(&Command::Heartbeat).await,
        Err(Error::Transport)
    ));
    assert!(poll!(peer.next()).is_pending());
}

#[tokio::test(start_paused = true)]
async fn application_ack_allows_next_heartbeat_and_does_not_reconnect_after_timeout() {
    let (mut gateway, mut peer) = pair().await;
    let mut next = Box::pin(gateway.next());
    assert!(poll!(next.as_mut()).is_pending());
    tokio::time::advance(Duration::from_secs(25)).await;
    assert!(poll!(next.as_mut()).is_pending());
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Text(_)
    ));
    peer.send(Message::text(r#"{"type":"heartbeat_ack"}"#))
        .await
        .unwrap();
    assert_eq!(next.await.unwrap().unwrap().kind(), "heartbeat_ack");
    let mut next = Box::pin(gateway.next());
    tokio::time::advance(Duration::from_secs(25)).await;
    assert!(poll!(next.as_mut()).is_pending());
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Text(_)
    ));
    tokio::time::advance(Duration::from_secs(25)).await;
    assert!(matches!(next.await, Err(Error::HeartbeatTimeout)));
    assert!(gateway.next().await.unwrap().is_none());
}

#[tokio::test(start_paused = true)]
async fn protocol_ping_is_answered_but_pong_is_not_an_application_ack() {
    let (mut gateway, mut peer) = pair().await;
    let mut next = Box::pin(gateway.next());
    assert!(poll!(next.as_mut()).is_pending());
    peer.send(Message::Ping(Vec::new().into())).await.unwrap();
    assert!(poll!(next.as_mut()).is_pending());
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Pong(_)
    ));
    tokio::time::advance(Duration::from_secs(25)).await;
    assert!(poll!(next.as_mut()).is_pending());
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Text(_)
    ));
    peer.send(Message::Pong(Vec::new().into())).await.unwrap();
    assert!(poll!(next.as_mut()).is_pending());
    tokio::time::advance(Duration::from_secs(25)).await;
    assert!(matches!(next.await, Err(Error::HeartbeatTimeout)));
}

#[tokio::test(start_paused = true)]
async fn cancelling_a_pending_read_does_not_reset_heartbeat_deadline_or_ack_state() {
    let (mut gateway, mut peer) = pair().await;
    let mut next = Box::pin(gateway.next());
    assert!(poll!(next.as_mut()).is_pending());
    tokio::time::advance(Duration::from_secs(25)).await;
    assert!(poll!(next.as_mut()).is_pending());
    peer.next().await.unwrap().unwrap();
    drop(next);
    let mut next = Box::pin(gateway.next());
    tokio::time::advance(Duration::from_secs(25)).await;
    assert!(matches!(
        poll!(next.as_mut()),
        std::task::Poll::Ready(Err(Error::HeartbeatTimeout))
    ));
}

#[tokio::test(start_paused = true)]
async fn an_acknowledged_heartbeat_measures_the_round_trip() {
    let (mut gateway, mut peer) = pair().await;
    assert_eq!(gateway.take_round_trip(), None);
    let mut next = Box::pin(gateway.next());
    tokio::time::advance(Duration::from_secs(25)).await;
    assert!(poll!(next.as_mut()).is_pending());
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Text(_)
    ));
    tokio::time::advance(Duration::from_millis(42)).await;
    peer.send(Message::text(r#"{"type":"heartbeat_ack"}"#))
        .await
        .unwrap();
    assert_eq!(next.await.unwrap().unwrap().kind(), "heartbeat_ack");
    assert_eq!(gateway.take_round_trip(), Some(Duration::from_millis(42)));
    assert_eq!(gateway.take_round_trip(), None, "taken once");
    // An acknowledgement nothing scheduled waits for measures nothing.
    peer.send(Message::text(r#"{"type":"heartbeat_ack"}"#))
        .await
        .unwrap();
    tokio::time::advance(Duration::from_millis(500)).await;
    assert_eq!(
        gateway.next().await.unwrap().unwrap().kind(),
        "heartbeat_ack"
    );
    assert_eq!(gateway.take_round_trip(), None);
}

#[tokio::test(start_paused = true)]
async fn a_check_sends_a_heartbeat_now_and_a_silent_socket_ends_at_its_deadline() {
    let (mut gateway, mut peer) = pair().await;
    tokio::time::advance(Duration::from_secs(3)).await;
    gateway.check_now(Duration::from_secs(5)).await.unwrap();
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Text(text) if text == HEARTBEAT
    ));
    let mut next = Box::pin(gateway.next());
    tokio::time::advance(Duration::from_secs(4)).await;
    assert!(poll!(next.as_mut()).is_pending());
    tokio::time::advance(Duration::from_secs(1)).await;
    assert!(matches!(next.await, Err(Error::HeartbeatTimeout)));
}

#[tokio::test(start_paused = true)]
async fn a_check_answered_in_time_keeps_the_socket() {
    let (mut gateway, mut peer) = pair().await;
    gateway.check_now(Duration::from_secs(5)).await.unwrap();
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Text(_)
    ));
    peer.send(Message::text(r#"{"type":"heartbeat_ack"}"#))
        .await
        .unwrap();
    assert_eq!(
        gateway.next().await.unwrap().unwrap().kind(),
        "heartbeat_ack"
    );
    // The deadline passes with the check answered: a regular heartbeat goes, nothing ends.
    let mut next = Box::pin(gateway.next());
    tokio::time::advance(Duration::from_secs(5)).await;
    assert!(poll!(next.as_mut()).is_pending());
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Text(_)
    ));
    tokio::time::advance(Duration::from_secs(20)).await;
    assert!(poll!(next.as_mut()).is_pending());
}

#[tokio::test(start_paused = true)]
async fn a_second_check_never_grants_a_silent_socket_more_time() {
    let (mut gateway, mut peer) = pair().await;
    gateway.check_now(Duration::from_secs(5)).await.unwrap();
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Text(_)
    ));
    tokio::time::advance(Duration::from_secs(3)).await;
    gateway.check_now(Duration::from_secs(5)).await.unwrap();
    let mut next = Box::pin(gateway.next());
    tokio::time::advance(Duration::from_secs(1)).await;
    assert!(poll!(next.as_mut()).is_pending());
    // Due 5 s after the first check, not 5 s after the second.
    tokio::time::advance(Duration::from_secs(1)).await;
    assert!(matches!(next.await, Err(Error::HeartbeatTimeout)));
}

#[tokio::test(start_paused = true)]
async fn an_answer_from_before_the_check_does_not_pass_it() {
    let (mut gateway, mut peer) = pair().await;
    let mut next = Box::pin(gateway.next());
    tokio::time::advance(Duration::from_secs(25)).await;
    assert!(poll!(next.as_mut()).is_pending());
    assert!(matches!(
        peer.next().await.unwrap().unwrap(),
        Message::Text(_)
    ));
    drop(next);
    // The scheduled heartbeat's answer is already on its way when the check comes.
    peer.send(Message::text(r#"{"type":"heartbeat_ack"}"#))
        .await
        .unwrap();
    gateway.check_now(Duration::from_secs(5)).await.unwrap();
    assert!(
        matches!(peer.next().await.unwrap().unwrap(), Message::Text(text) if text == HEARTBEAT)
    );
    assert_eq!(
        gateway.next().await.unwrap().unwrap().kind(),
        "heartbeat_ack"
    );
    assert_eq!(
        gateway.take_round_trip(),
        None,
        "the check's own heartbeat still waits"
    );
    let next = Box::pin(gateway.next());
    tokio::time::advance(Duration::from_secs(5)).await;
    assert!(matches!(next.await, Err(Error::HeartbeatTimeout)));
}
