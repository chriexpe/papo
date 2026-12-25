//! Owns TCP proofs of the reactions the fixture keeps on request; leaves scripted totals and
//! ownership to the history tests.

mod test_client;

use papo_api::{
    gateway::{Event, KnownEvent},
    wire::{MessageReactionList, ReactionRequest},
};
use papo_test_server::{Config, Error, HistorySeed, TestServer};
use serde_json::{Value, json};
use test_client::{Account, resource_event};

const CHANNEL: &str = "10000000-0000-4000-8000-000000000001";
const MESSAGE: &str = "20000000-0000-4000-8000-000000000001";
const HEART: &str = "\u{2764}\u{fe0f}";
const THUMB: &str = "\u{1f44d}";

async fn with_one_message() -> Result<TestServer, Error> {
    TestServer::start(Config {
        history: vec![HistorySeed {
            channel_id: CHANNEL.into(),
            author_id: "30000000-0000-4000-8000-000000000001".into(),
            first_message_id: MESSAGE.into(),
            count: 1,
            first_created_at: "2026-01-01T00:00:00.000000Z".into(),
            timestamp_step_us: 1,
            equal_timestamp_count: 1,
        }],
        ..Config::default()
    })
    .await
}

fn emoji(glyph: &str) -> ReactionRequest {
    ReactionRequest {
        unicode: Some(glyph.into()),
        ..ReactionRequest::default()
    }
}

fn path() -> String {
    format!("/channels/{CHANNEL}/messages/{MESSAGE}/reactions")
}

/// The status of adding or taking back a reaction over HTTP.
async fn ask(account: &Account, glyph: &str, add: bool) -> Result<u16, Error> {
    let url = format!("{}{}", account.base, path());
    let request = if add {
        account.http.post(url)
    } else {
        account.http.delete(url)
    };
    let response = request
        .header("Cookie", &account.cookie)
        .json(&emoji(glyph))
        .send()
        .await;
    Ok(response.map_err(|_| Error::Connection)?.status().as_u16())
}

/// The message's totals and this account's own reactions, as the history lists them.
async fn drawn(account: &Account) -> Result<(Vec<(String, i64)>, Vec<String>), Error> {
    let page: Value = account
        .get(&format!("/channels/{CHANNEL}/messages"))
        .await?;
    let message = &page["messages"][0];
    let glyph = |value: &Value| value["unicode"].as_str().unwrap_or_default().to_owned();
    let list = |key: &str| message[key].as_array().cloned().unwrap_or_default();
    let totals = list("reactions")
        .iter()
        .map(|total| (glyph(total), total["count"].as_i64().unwrap_or_default()))
        .collect();
    Ok((totals, list("user_reactions").iter().map(glyph).collect()))
}

fn total(glyph: &str, count: i64) -> (String, i64) {
    (glyph.into(), count)
}

#[tokio::test]
async fn a_reaction_changes_nothing_until_they_are_kept() -> Result<(), Error> {
    let server = with_one_message().await?;
    let account = Account::register(&server, "first").await?;
    assert_eq!(ask(&account, THUMB, true).await?, 201);
    assert_eq!(drawn(&account).await?, (vec![], vec![]));
    let refused = server.react(&account.id, MESSAGE, emoji(THUMB), true).await;
    assert!(matches!(refused, Err(Error::Configuration)));
    server.shutdown().await
}

#[tokio::test]
async fn a_kept_reaction_counts_belongs_to_its_account_and_is_told() -> Result<(), Error> {
    let server = with_one_message().await?;
    server.keep_reactions().await;
    let first = Account::register(&server, "first").await?;
    let second = Account::register(&server, "second").await?;
    let mut socket = second.socket(&server).await?;
    test_client::next(&mut socket).await?;

    server
        .react(&second.id, MESSAGE, emoji(HEART), true)
        .await?;
    assert_eq!(ask(&first, THUMB, true).await?, 201);
    assert_eq!(ask(&first, HEART, true).await?, 201);
    assert_eq!(ask(&first, HEART, true).await?, 200);
    assert_eq!(ask(&second, HEART, false).await?, 204);
    assert_eq!(ask(&second, HEART, false).await?, 404);

    let mut told = Vec::new();
    for _ in 0..5 {
        let Event::Known(KnownEvent::ReactUpdate(event)) = resource_event(&mut socket).await?
        else {
            return Err(Error::Connection);
        };
        told.push((event.unicode.unwrap_or_default(), event.count));
    }
    let expected = [(HEART, 1), (THUMB, 1), (HEART, 2), (HEART, 2), (HEART, 1)];
    assert_eq!(told, expected.map(|(glyph, count)| total(glyph, count)));
    // The heart that is left came after the thumb.
    let totals = vec![total(THUMB, 1), total(HEART, 1)];
    let own = vec![HEART.to_owned(), THUMB.to_owned()];
    assert_eq!(drawn(&first).await?, (totals.clone(), own));
    assert_eq!(drawn(&second).await?, (totals, vec![]));

    assert_eq!(ask(&first, HEART, false).await?, 204);
    assert_eq!(drawn(&first).await?.0, [total(THUMB, 1)]);
    server.shutdown().await
}

#[tokio::test]
async fn who_reacted_comes_in_pages_of_a_hundred_in_either_order() -> Result<(), Error> {
    let server = with_one_message().await?;
    server.keep_reactions().await;
    let reader = Account::register(&server, "reader").await?;
    let users: Vec<_> = (0..101)
        .map(|index| format!("40000000-0000-4000-8000-{index:012}"))
        .collect();
    for user in &users {
        server.react(user, MESSAGE, emoji(THUMB), true).await?;
    }

    let first: MessageReactionList = reader.get(&format!("{}?order=asc", path())).await?;
    assert_eq!(first.has_more, Some(true));
    let group = first.reactions.ok_or(Error::Connection)?.remove(0);
    assert_eq!(group.count, Some(100));
    let last = group.users.ok_or(Error::Connection)?.remove(99);
    assert_eq!(last.user_id.as_ref(), Some(&users[99]));

    let cursor = url::form_urlencoded::Serializer::new(String::new())
        .append_pair("since", &last.created_at.ok_or(Error::Connection)?)
        .append_pair("last_id", &last.id.ok_or(Error::Connection)?)
        .append_pair("order", "asc")
        .finish();
    let second: Value = reader.get(&format!("{}?{cursor}", path())).await?;
    assert_eq!(second["has_more"], false);
    let left = &second["reactions"][0]["users"];
    assert_eq!(left.as_array().map(Vec::len), Some(1));
    assert_eq!(left[0]["user_id"], json!(users[100]));

    let newest: Value = reader.get(&path()).await?;
    let first = &newest["reactions"][0]["users"][0];
    assert_eq!(first["user_id"], json!(users[100]));
    server.shutdown().await
}

#[tokio::test]
async fn a_kept_reaction_is_refused_as_the_backend_refuses_it() -> Result<(), Error> {
    let server = with_one_message().await?;
    server.keep_reactions().await;
    let account = Account::register(&server, "first").await?;
    let other = Account::register(&server, "second").await?;
    let glyphs: Vec<_> = (0..20)
        .filter_map(|index| char::from_u32(0x1f600 + index))
        .map(String::from)
        .collect();
    for glyph in &glyphs {
        server.react(&other.id, MESSAGE, emoji(glyph), true).await?;
    }
    assert_eq!(ask(&account, THUMB, true).await?, 409);
    assert_eq!(ask(&account, &glyphs[19], true).await?, 201);
    assert_eq!(ask(&account, "", true).await?, 400);
    server
        .set_channel_readable(&account.id, CHANNEL, false)
        .await?;
    assert_eq!(ask(&account, &glyphs[0], true).await?, 403);
    server.delete_message(MESSAGE).await?;
    assert_eq!(ask(&other, &glyphs[0], false).await?, 404);
    server.shutdown().await
}
