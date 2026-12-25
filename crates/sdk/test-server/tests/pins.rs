//! Owns TCP proofs of the pins that clients ask for; leaves pins at an exact time to the history
//! tests.

mod test_client;

use papo_api::{
    gateway::{Event, KnownEvent},
    wire::{PinnedMessage, PinnedMessageList, RoleListResponse, UserProfile},
};
use papo_test_server::{Config, Error, HistorySeed, TestServer};
use test_client::{Account, resource_event};

const CHANNEL: &str = "10000000-0000-4000-8000-000000000001";
const OTHER_CHANNEL: &str = "10000000-0000-4000-8000-000000000002";
/// More than a channel may pin.
const MESSAGES: usize = 101;

async fn with_messages() -> Result<TestServer, Error> {
    let seed = |channel: &str, first: usize| HistorySeed {
        channel_id: channel.into(),
        author_id: "30000000-0000-4000-8000-000000000001".into(),
        first_message_id: message(first),
        count: MESSAGES,
        first_created_at: "2026-01-01T00:00:00.000000Z".into(),
        timestamp_step_us: 1,
        equal_timestamp_count: 1,
    };
    TestServer::start(Config {
        history: vec![seed(CHANNEL, 1), seed(OTHER_CHANNEL, 1_000)],
        ..Config::default()
    })
    .await
}

fn message(ordinal: usize) -> String {
    format!("20000000-0000-4000-8000-{ordinal:012x}")
}

async fn ask(
    account: &Account,
    channel: &str,
    message: &str,
    pin: bool,
) -> Result<reqwest::Response, Error> {
    let url = format!("{}/channels/{channel}/messages/{message}/pin", account.base);
    let request = if pin {
        account.http.post(url)
    } else {
        account.http.delete(url)
    };
    request
        .header("Cookie", &account.cookie)
        .send()
        .await
        .map_err(|_| Error::Connection)
}

/// The IDs that the channel lists, in its order.
async fn pinned(account: &Account) -> Result<Vec<String>, Error> {
    let list: PinnedMessageList = account.get(&format!("/channels/{CHANNEL}/pinned")).await?;
    let messages = list.pinned.unwrap_or_default();
    Ok(messages.into_iter().filter_map(|pin| pin.id).collect())
}

#[tokio::test]
async fn a_pin_is_listed_after_the_earlier_ones_and_told_once() -> Result<(), Error> {
    let server = with_messages().await?;
    let first = Account::register(&server, "first").await?;
    let second = Account::register(&server, "second").await?;
    let mut socket = second.socket(&server).await?;
    test_client::next(&mut socket).await?;

    let created = ask(&first, CHANNEL, &message(7), true).await?;
    assert_eq!(created.status().as_u16(), 201);
    let created: PinnedMessage = created.json().await.map_err(|_| Error::Connection)?;
    assert_eq!(created.pinned_by.as_deref(), Some(first.id.as_str()));
    server.pin(&message(3), true).await?;
    let repeated = ask(&second, CHANNEL, &message(7), true).await?;
    assert_eq!(repeated.status().as_u16(), 200);
    let repeated: PinnedMessage = repeated.json().await.map_err(|_| Error::Connection)?;
    assert_eq!(repeated.pinned_at, created.pinned_at);

    assert_eq!(pinned(&second).await?, [message(7), message(3)]);
    let removed = ask(&second, CHANNEL, &message(7), false).await?;
    assert_eq!(removed.status().as_u16(), 204);
    assert_eq!(pinned(&first).await?, [message(3)]);

    let mut told = Vec::new();
    for _ in 0..3 {
        let Event::Known(KnownEvent::MessagePin(event)) = resource_event(&mut socket).await? else {
            return Err(Error::Connection);
        };
        told.push((event.message_id, event.is_pinned));
    }
    assert_eq!(
        told,
        [(message(7), true), (message(3), true), (message(7), false)]
    );
    server.shutdown().await
}

#[tokio::test]
async fn the_backends_refusals_are_kept() -> Result<(), Error> {
    let server = with_messages().await?;
    let account = Account::register(&server, "first").await?;
    let status = async |channel: &str, message: String, pin: bool| {
        Ok::<_, Error>(ask(&account, channel, &message, pin).await?.status())
    };
    assert_eq!(status(CHANNEL, message(1), false).await?.as_u16(), 404);
    assert_eq!(status(OTHER_CHANNEL, message(1), true).await?.as_u16(), 404);
    for ordinal in 1..MESSAGES {
        server.pin(&message(ordinal), true).await?;
    }
    assert_eq!(
        status(CHANNEL, message(MESSAGES), true).await?.as_u16(),
        409
    );
    // Every channel has its own pins.
    let elsewhere = status(OTHER_CHANNEL, message(1_000), true).await?;
    assert_eq!(elsewhere.as_u16(), 201);
    server
        .set_channel_readable(&account.id, CHANNEL, false)
        .await?;
    assert_eq!(status(CHANNEL, message(1), false).await?.as_u16(), 403);
    server.shutdown().await
}

#[tokio::test]
async fn an_account_that_may_pin_has_a_role_that_does_only_that() -> Result<(), Error> {
    let server = with_messages().await?;
    let account = Account::register(&server, "first").await?;
    server.let_pin(&account.id).await?;
    let profile: UserProfile = account
        .get(&format!("/users/{}/profile", account.id))
        .await?;
    let roles: RoleListResponse = account.get("/roles").await?;
    let roles = roles.roles.unwrap_or_default();
    let assigned = profile.roles.unwrap_or_default();
    assert_eq!((roles.len(), assigned.len()), (1, 1));
    assert_eq!(roles[0].id, assigned[0].id);
    let allowed = roles[0].permissions.clone().unwrap_or_default();
    assert_eq!(allowed.pin_message, Some(true));
    assert_eq!(allowed.manage_server, None);
    server.shutdown().await
}
