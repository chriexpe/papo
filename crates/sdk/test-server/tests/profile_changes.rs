//! Owns TCP proofs of what everyone hears of a profile that its person changed; leaves the change
//! itself to the operation fixtures.

mod test_client;

use base64::{Engine as _, engine::general_purpose::STANDARD as BASE64};
use papo_api::gateway::{Event, KnownEvent, PresenceUpdateEvent};
use papo_test_server::{Config, Error, TestServer};
use serde_json::{Value, json};
use test_client::{Account, next, resource_event};

/// The status of changing this part of the account's own profile, or its words without a part.
async fn change(account: &Account, part: &str, body: Value) -> Result<u16, Error> {
    let response = account
        .http
        .put(format!("{}/users/{}{part}", account.base, account.id))
        .header("Cookie", &account.cookie)
        .json(&body)
        .send()
        .await;
    Ok(response.map_err(|_| Error::Connection)?.status().as_u16())
}

fn words() -> Value {
    json!({"nickname": "Lia", "status": "Back at four", "description": "Bakes", "typing": "kneads"})
}

async fn served(account: &Account, path: &str) -> Result<(u16, Vec<u8>), Error> {
    let response = account
        .http
        .get(format!("{}{path}", account.base))
        .header("Cookie", &account.cookie)
        .send()
        .await
        .map_err(|_| Error::Connection)?;
    let status = response.status().as_u16();
    let bytes = response.bytes().await.map_err(|_| Error::Connection)?;
    Ok((status, bytes.to_vec()))
}

fn presence(event: Event) -> Result<PresenceUpdateEvent, Error> {
    match event {
        Event::Known(KnownEvent::PresenceUpdate(event)) => Ok(*event),
        _ => Err(Error::Connection),
    }
}

#[tokio::test]
async fn a_changed_profile_is_told_to_nobody_until_that_is_asked_for() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    let account = Account::register(&server, "first").await?;
    let reader = Account::register(&server, "second").await?;
    let mut socket = account.socket(&server).await?;
    next(&mut socket).await?;
    assert_eq!(change(&account, "", words()).await?, 200);

    server.announce_profiles().await;
    let untouched: Value = reader.get(&format!("/users/{}/profile", reader.id)).await?;
    assert_eq!(untouched.get("nickname"), Some(&Value::Null));
    assert_eq!(
        change(&account, "/status", json!({"status": "busy"})).await?,
        200
    );
    // The first to arrive.
    assert_eq!(presence(next(&mut socket).await?)?.status, "busy");
    server.shutdown().await
}

#[tokio::test]
async fn names_words_and_presence_are_told_together() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    server.announce_profiles().await;
    let account = Account::register(&server, "first").await?;
    let reader = Account::register(&server, "second").await?;
    let mut socket = reader.socket(&server).await?;
    next(&mut socket).await?;

    assert_eq!(
        change(&account, "/status", json!({"status": "away"})).await?,
        200
    );
    assert_eq!(presence(next(&mut socket).await?)?.status, "away");
    assert_eq!(change(&account, "", words()).await?, 200);
    let heard = presence(next(&mut socket).await?)?;
    assert_eq!((&*heard.user_id, &*heard.status), (&*account.id, "away"));
    assert_eq!(heard.nickname.as_deref(), Some("Lia"));
    assert_eq!(heard.status_message.as_deref(), Some("Back at four"));
    assert_eq!(heard.typing.as_deref(), Some("kneads"));
    assert_eq!(
        change(&account, "/status", json!({"status": null})).await?,
        200
    );
    assert_eq!(presence(next(&mut socket).await?)?.status, "online");
    server.shutdown().await
}

#[tokio::test]
async fn new_pictures_are_served_and_only_the_photo_is_told() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    server.announce_profiles().await;
    let account = Account::register(&server, "first").await?;
    let mut socket = account.socket(&server).await?;
    next(&mut socket).await?;
    // As large as the backend takes one.
    let picture = vec![7; 2 * 1024 * 1024];
    let blob = BASE64.encode(&picture);

    let banner = json!({"banner": blob, "banner_format": "png"});
    assert_eq!(change(&account, "/banner", banner).await?, 200);
    let photo = json!({"avatar": blob, "avatar_format": "png"});
    assert_eq!(change(&account, "/avatar", photo).await?, 200);
    let Event::Known(KnownEvent::AvatarUpdate(event)) = resource_event(&mut socket).await? else {
        return Err(Error::Connection);
    };
    assert_eq!(event.user_id, account.id);
    let path = format!("/users/{}/avatar", account.id);
    assert_eq!(served(&account, &path).await?, (200, picture.clone()));

    let profile = async || {
        let path = format!("/users/{}/profile", account.id);
        account.get::<Value>(&path).await
    };
    let name = profile().await?["banner_media"]
        .as_str()
        .ok_or(Error::Connection)?
        .to_owned();
    assert_eq!(name.len(), 64);
    let path = format!("/media/{name}");
    assert_eq!(served(&account, &path).await?, (200, picture));

    let none = json!({"banner": "", "banner_format": ""});
    assert_eq!(change(&account, "/banner", none).await?, 200);
    assert!(profile().await?["banner_media"].is_null());
    server.shutdown().await
}
