//! Owns TCP proofs of what another server password does to those who are signed in.

#[expect(dead_code, reason = "no resource event is waited for")]
mod test_client;

use futures_util::StreamExt;
use papo_test_server::{Config, Error, TestServer};
use serde_json::{Value, json};
use test_client::Account;

async fn change(account: &Account, body: Value) -> Result<u16, Error> {
    let response = account
        .http
        .patch(format!("{}/server", account.base))
        .header("Cookie", &account.cookie)
        .json(&body)
        .send()
        .await
        .map_err(|_| Error::Connection)?;
    Ok(response.status().as_u16())
}

#[tokio::test]
async fn another_password_ends_every_session_and_connection() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    let owner = Account::register(&server, "owner").await?;
    let guest = Account::register(&server, "guest").await?;
    let mut socket = guest.socket(&server).await?;

    let closed = json!({"public": false, "password": "long enough for it"});
    assert_eq!(change(&owner, closed).await?, 200);

    while let Some(Ok(message)) = socket.next().await {
        if message.is_close() {
            break;
        }
    }
    assert_eq!(server.active_sessions("owner").await, 0);
    assert_eq!(server.active_sessions("guest").await, 0);
    assert_eq!(change(&owner, json!({"public": true})).await?, 401);
    server.shutdown().await
}

#[tokio::test]
async fn another_name_leaves_everybody_signed_in() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    let owner = Account::register(&server, "owner").await?;
    let same_access = json!({"name": "Bakery", "public": true});
    assert_eq!(change(&owner, same_access).await?, 200);
    assert_eq!(server.active_sessions("owner").await, 1);
    server.shutdown().await
}
