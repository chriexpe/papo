//! A timeline asked for while its account's session is still being restored
//! (the keyring answers late, as it does at login), against an actual SDK
//! client and test server: the watch waits for the session and opens.

use std::sync::{Arc, mpsc};
use std::time::Duration;

use papo_sdk::secret::test_store::{Behavior, Operation, ScriptedSecretStore};
use papo_sdk::{
    AccountId, Client, ClientConfig, DataRoot, LoginRequest, RegisterRequest, UnixMicros, Uuid,
};
use papo_test_server::{Config, TestServer};
use rune::{Cx, El, Env, Runtime, Tx, col};
use tokio::sync::oneshot;

use crate::sdk_bridge::{Callback, Post, Updates};
use crate::timeline::TimelineKey;
use crate::timeline::watch::{Posted, Watch};

/// A guard against a hung watch, not a timing assumption: the wait ends as
/// soon as the watch posts.
const HANG_GUARD: Duration = Duration::from_secs(30);

/// How long the keyring keeps the restored client waiting.
const KEYRING_DELAY: Duration = Duration::from_millis(500);

struct Mailbox(mpsc::Sender<Callback<Seen>>);

impl Post<Seen> for Mailbox {
    fn post(&self, callback: Callback<Seen>) {
        let _ = self.0.send(callback);
    }
}

/// What the watch posted first.
#[derive(Default)]
struct Seen {
    first: Option<&'static str>,
}

#[expect(
    clippy::needless_pass_by_value,
    reason = "the watch's `Apply` hands each post over by value"
)]
fn apply(seen: &mut Seen, _: TimelineKey, _: u64, posted: Posted, _: &mut Tx) -> bool {
    let what = match posted {
        Posted::Opened(_) => "opened",
        Posted::Failed => "failed",
        Posted::Closed => "closed",
        _ => return false,
    };
    seen.first.get_or_insert(what);
    true
}

fn view(_: &Seen, _: &mut Cx<Seen>) -> El {
    col()
}

/// Registers and signs in one account on `server`, then closes the client so
/// the profile holds it as a saved account.
fn seed(root: &tempfile::TempDir, secrets: &Arc<ScriptedSecretStore>, address: &str) -> AccountId {
    let config = ClientConfig {
        insecure_loopback: true,
        ..ClientConfig::default()
    };
    let mut client = Client::open(DataRoot::new(root.path()), secrets.clone(), config).unwrap();
    let handle = client.handle();
    let account = client
        .block_on(async {
            let id = handle.add_server(address, UnixMicros(0)).await?.id;
            let auth = handle.auth(id)?;
            let username = "reader".to_owned();
            let password = "A".repeat(20) + "a1!";
            auth.register(RegisterRequest {
                username: username.clone(),
                password: password.clone(),
            })
            .await?;
            auth.login(LoginRequest { username, password }, UnixMicros(0))
                .await
                .map(|session| session.account())
        })
        .unwrap()
        .unwrap();
    client.shutdown().unwrap();
    account
}

#[test]
fn a_timeline_asked_for_before_its_session_is_restored_waits_and_opens() {
    let server_runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .unwrap();
    let server = server_runtime
        .block_on(TestServer::start(Config::default()))
        .unwrap();
    let channel = server_runtime
        .block_on(server.create_channel("general"))
        .unwrap();
    let channel: Uuid = channel.id.unwrap().parse().unwrap();
    let root = tempfile::tempdir().unwrap();
    let secrets = Arc::new(ScriptedSecretStore::default());
    let account = seed(&root, &secrets, &server.base_url());

    // The next run's keyring answers late, as a locked one does at login.
    secrets.push(Operation::Read, Behavior::Delay(KEYRING_DELAY));
    let config = ClientConfig {
        insecure_loopback: true,
        ..ClientConfig::default()
    };
    let mut client = Client::open(DataRoot::new(root.path()), secrets.clone(), config).unwrap();
    let handle = client.handle();
    assert!(
        handle.session(account).is_err(),
        "the session is not restored yet"
    );

    let (outbox, inbox) = mpsc::channel();
    let (_stop, stopped) = oneshot::channel();
    let watch = Watch {
        key: TimelineKey { account, channel },
        ticket: 1,
        anchor: None,
        window: None,
        offsets: Arc::new(|_| papo_sdk_ui::UtcOffset::from_seconds_east(0).unwrap()),
        apply,
    };
    let watching = server_runtime.spawn(watch.run(
        handle,
        Updates::for_test(Arc::new(Mailbox(outbox))),
        stopped,
    ));
    let mut ui = Runtime::new(Seen::default(), view, (100.0, 100.0), Env::default());
    let first = inbox.recv_timeout(HANG_GUARD).expect("the watch posts");
    ui.update_if(|seen, tx| first(seen, tx));
    assert_eq!(ui.state.first, Some("opened"));

    watching.abort();

    client.shutdown().unwrap();
    server_runtime.block_on(server.shutdown()).unwrap();
}
