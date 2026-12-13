//! A notification from an earlier run against an actual SDK client and test
//! server: its route finds the target on the current connection, and an
//! account this profile no longer has ends the wait at once.

use std::sync::Arc;
use std::time::Duration;

use papo_sdk::secret::test_store::ScriptedSecretStore;
use papo_sdk::{AccountId, Client, ClientConfig, DataRoot, Uuid};
use papo_test_server::{Config, TestServer};

use crate::notifier::route::Route;

fn route(account: AccountId, channel: Uuid) -> Route {
    Route {
        account,
        channel,
        message: Uuid::from_u128(7),
        at: None,
        direct: false,
    }
}

#[test]
fn a_route_finds_its_target_and_an_unknown_account_ends_the_wait_at_once()
-> Result<(), Box<dyn std::error::Error>> {
    let directory = tempfile::tempdir()?;
    let secrets = Arc::new(ScriptedSecretStore::default());
    let config = ClientConfig {
        insecure_loopback: true,
        ..ClientConfig::default()
    };
    let server_runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(1)
        .enable_all()
        .build()?;
    let server = server_runtime.block_on(TestServer::start(Config::default()))?;
    let channel = server_runtime.block_on(server.create_channel("general"))?;
    let channel: Uuid = channel.id.ok_or("the channel has an id")?.parse()?;
    let mut client = Client::open(DataRoot::new(directory.path()), secrets, config)?;
    let handle = client.handle();
    let (first, _) = client.block_on(super::selection::seed_accounts(
        handle.clone(),
        &server.base_url(),
    ))??;

    let found = client.block_on(async {
        tokio::time::timeout(
            Duration::from_secs(20),
            crate::shell::notified::restored(&handle, &route(first, channel)),
        )
        .await
    })??;
    let (session, target) = found.ok_or("the route opens")?;
    assert_eq!(session.account(), first);
    assert_eq!((target.account, target.channel), (first, channel));
    assert_eq!(target.generation, session.generation());

    let stranger = AccountId::new(first.server(), Uuid::from_u128(99));
    let gone = client.block_on(async {
        tokio::time::timeout(
            Duration::from_secs(5),
            crate::shell::notified::restored(&handle, &route(stranger, channel)),
        )
        .await
    })??;
    assert!(gone.is_none(), "ends at once, not at the deadline");
    client.shutdown()?;
    Ok(())
}
