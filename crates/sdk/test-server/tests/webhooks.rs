//! Owns TCP proofs of the webhooks that the fixture keeps; their pictures through the SDK are its
//! own tests'.

#[expect(dead_code, reason = "nothing here is announced, so nobody listens")]
mod test_client;

use papo_api::wire::{Webhook, WebhookListResponse};
use papo_test_server::{Config, Error, TestServer};
use reqwest::Method;
use serde_json::{Value, json};
use test_client::Account;

async fn ask(
    account: &Account,
    method: Method,
    path: &str,
    body: Value,
) -> Result<reqwest::Response, Error> {
    account
        .http
        .request(method, format!("{}{path}", account.base))
        .header("Cookie", &account.cookie)
        .json(&body)
        .send()
        .await
        .map_err(|_| Error::Connection)
}

async fn listed(account: &Account) -> Result<Vec<Webhook>, Error> {
    let list: WebhookListResponse = account.get("/webhooks").await?;
    Ok(list.webhooks.unwrap_or_default())
}

#[tokio::test]
async fn a_webhook_is_made_renamed_and_revoked() -> Result<(), Error> {
    let server = TestServer::start(Config::default()).await?;
    let channel = server.create_channel("deploys").await?.id;
    let account = Account::register(&server, "keeper").await?;

    let request = json!({"channel_id": channel, "name": "Builds"});
    let made: Value = ask(&account, Method::POST, "/webhooks", request)
        .await?
        .json()
        .await
        .map_err(|_| Error::Connection)?;
    assert!(made["token"].is_string());
    let path = format!("/webhooks/{}", made["id"].as_str().unwrap_or_default());

    for (name, kept) in [("Deploys", Some("Deploys")), ("", None)] {
        let renamed = ask(
            &account,
            Method::PATCH,
            &path,
            json!({"display_name": name}),
        )
        .await?;
        assert_eq!(renamed.status(), 200);
        assert_eq!(listed(&account).await?[0].display_name.as_deref(), kept);
    }

    let revoked = ask(&account, Method::DELETE, &path, Value::Null).await?;
    assert_eq!(revoked.status(), 204);
    assert!(listed(&account).await?.is_empty());
    let again = ask(&account, Method::DELETE, &path, Value::Null).await?;
    assert_eq!(again.status(), 404);
    server.shutdown().await
}
