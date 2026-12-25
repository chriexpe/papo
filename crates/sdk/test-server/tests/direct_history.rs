//! Owns TCP proofs that a listed direct conversation holds messages and read marks for its
//! members alone; leaves channel history and read ordering to their own tests.

mod test_client;

use papo_api::{
    gateway::{Event, HeartbeatAckEvent, KnownEvent},
    wire::{DirectConversation, DirectConversationList, Message, UserSummary},
};
use papo_test_server::{Config, Error, TestServer};
use serde_json::{Value, json};
use test_client::{Account, resource_event};

const DIRECT: &str = "70000000-0000-4000-8000-000000000001";
const FIRST: &str = "20000000-0000-4000-8000-000000000001";
const SECOND: &str = "20000000-0000-4000-8000-000000000002";
const ACK: &str = "2026-02-01T00:00:00.654321Z";

fn with(peer: &Account) -> DirectConversation {
    DirectConversation {
        id: DIRECT.into(),
        user: UserSummary {
            id: Some(peer.id.clone()),
            ..UserSummary::default()
        },
        created_at: "2026-01-01T00:00:00Z".into(),
        ..DirectConversation::default()
    }
}

/// Two accounts in a direct conversation, and one outside it.
async fn members_and_outsider(server: &TestServer) -> Result<[Account; 3], Error> {
    let first = Account::register(server, "first").await?;
    let second = Account::register(server, "second").await?;
    let outsider = Account::register(server, "outsider").await?;
    server
        .set_direct_conversations(&first.id, vec![with(&second)])
        .await?;
    server
        .set_direct_conversations(&second.id, vec![with(&first)])
        .await?;
    Ok([first, second, outsider])
}

fn message(id: &str, author: &Account, second: u32) -> Message {
    Message {
        id: Some(id.into()),
        channel_id: Some(DIRECT.into()),
        author_id: Some(author.id.clone()),
        content: Some("synthetic".into()),
        created_at: Some(format!("2026-01-01T00:00:{second:02}.000000Z")),
        ..Message::default()
    }
}

async fn status(request: reqwest::RequestBuilder, account: &Account) -> Result<u16, Error> {
    let response = request.header("Cookie", &account.cookie).send().await;
    Ok(response.map_err(|_| Error::Connection)?.status().as_u16())
}

async fn write(account: &Account) -> Result<u16, Error> {
    let form = reqwest::multipart::Form::new()
        .text("channel_id", DIRECT)
        .text("content", "synthetic");
    let request = account.http.post(format!("{}/messages", account.base));
    status(request.multipart(form), account).await
}

async fn read(account: &Account, message: &str) -> Result<u16, Error> {
    let url = format!("{}/channels/{DIRECT}/read", account.base);
    let request = account.http.put(url).json(&json!({"message_id": message}));
    status(request, account).await
}

#[tokio::test]
async fn members_read_and_write_and_nobody_else_does() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    let [first, second, outsider] = members_and_outsider(&server).await?;
    server
        .seed_messages(DIRECT, vec![message(FIRST, &second, 0)])
        .await?;

    assert_eq!(write(&first).await?, 201);
    let page: Value = second.get(&format!("/channels/{DIRECT}/messages")).await?;
    assert_eq!(page["messages"].as_array().map(Vec::len), Some(2));

    let history = format!("{}/channels/{DIRECT}/messages", outsider.base);
    assert_eq!(status(outsider.http.get(history), &outsider).await?, 403);
    assert_eq!(write(&outsider).await?, 403);
    assert_eq!(read(&outsider, FIRST).await?, 403);
    server.shutdown().await
}

#[tokio::test]
async fn a_message_reaches_the_members_and_then_the_conversation_as_it_stands() -> Result<(), Error>
{
    let server = TestServer::start(Config::default()).await?;
    let [first, second, outsider] = members_and_outsider(&server).await?;
    let mut member_socket = first.socket(&server).await?;
    let mut outside_socket = outsider.socket(&server).await?;
    test_client::next(&mut member_socket).await?;
    test_client::next(&mut outside_socket).await?;

    server.publish_message(message(FIRST, &second, 0)).await?;
    // The next event for everybody shows that the outsider was sent nothing before it.
    server
        .emit_event(KnownEvent::HeartbeatAck(Box::new(HeartbeatAckEvent {})))
        .await?;

    let kind = resource_event(&mut member_socket).await?.kind().to_owned();
    assert_eq!(kind, "message");
    let Event::Known(KnownEvent::DMUpdate(update)) = resource_event(&mut member_socket).await?
    else {
        return Err(Error::Connection);
    };
    let last = update.dm.last_message.ok_or(Error::Connection)?;
    assert_eq!(last.id.as_deref(), Some(FIRST));
    assert_eq!(last.author_username.as_deref(), Some("second"));
    let kind = resource_event(&mut outside_socket).await?.kind().to_owned();
    assert_eq!(kind, "heartbeat_ack");
    server.shutdown().await
}

#[tokio::test]
async fn the_list_follows_the_history_and_each_members_own_mark() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    let [first, second, _] = members_and_outsider(&server).await?;
    let written = vec![message(FIRST, &second, 0), message(SECOND, &second, 1)];
    server.seed_messages(DIRECT, written).await?;
    server.set_read_acknowledged_at(ACK).await?;
    assert_eq!(read(&first, SECOND).await?, 204);

    let read: DirectConversationList = first.get("/dms").await?;
    let unread: DirectConversationList = second.get("/dms").await?;
    assert_eq!(read.dms[0].last_read_message.as_deref(), Some(SECOND));
    assert_eq!(read.dms[0].last_read_at.as_deref(), Some(ACK));
    assert_eq!(unread.dms[0].last_read_message, None);
    for list in [read, unread] {
        let last = list.dms[0].last_message.as_ref();
        assert_eq!(last.and_then(|last| last.id.as_deref()), Some(SECOND));
    }
    server.shutdown().await
}
