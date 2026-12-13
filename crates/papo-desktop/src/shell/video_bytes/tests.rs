//! Exit while a native poster pipeline reads an admitted SDK stream whose next range is held,
//! and which failures to open a stream can never be retried.

use std::sync::{Arc, mpsc};
use std::time::Duration;

use papo_sdk::secret::test_store::ScriptedSecretStore;
use papo_sdk::{
    Client, ClientConfig, DataRoot, LoginRequest, MediaSource, RegisterRequest, UnixMicros, Uuid,
};
use papo_test_server::{Config, EncodedMedia, TestServer};
use tokio_util::sync::CancellationToken;

use super::ByteSource;
use crate::playback::PlaybackFailure;

/// Signals when appsrc enters a real SDK range read, forwarding the pipeline's stop token.
struct Observed {
    source: Arc<dyn ByteSource>,
    started: mpsc::Sender<()>,
}

impl ByteSource for Observed {
    fn length_bytes(&self) -> Option<u64> {
        self.source.length_bytes()
    }
    fn read(&self, offset: u64, length: u64) -> Option<Vec<u8>> {
        self.source.read(offset, length)
    }
    fn read_until_stopped(
        &self,
        offset: u64,
        length: u64,
        stopped: &CancellationToken,
    ) -> Option<Vec<u8>> {
        let _ = self.started.send(());
        self.source.read_until_stopped(offset, length, stopped)
    }
}

/// A client in `root` with one account registered and signed in on `server`.
fn signed_in(
    runtime: &tokio::runtime::Runtime,
    server: &TestServer,
    root: &std::path::Path,
) -> Result<(Client, papo_sdk::AccountId), Box<dyn std::error::Error>> {
    let client = Client::open(
        DataRoot::new(root),
        Arc::new(ScriptedSecretStore::default()),
        ClientConfig {
            insecure_loopback: true,
            request_timeout: Duration::from_secs(45),
            ..ClientConfig::default()
        },
    )?;
    let handle = client.handle();
    let account = runtime.block_on(async {
        let server_id = handle
            .add_server(&server.base_url(), UnixMicros(0))
            .await?
            .id;
        let auth = handle.auth(server_id)?;
        let username = "poster".to_owned();
        let password = "A".repeat(20) + "a1!";
        auth.register(RegisterRequest {
            username: username.clone(),
            password: password.clone(),
        })
        .await?;
        let session = auth
            .login(LoginRequest { username, password }, UnixMicros(0))
            .await?;
        Ok::<_, papo_sdk::ClientError>(session.account())
    })?;
    Ok((client, account))
}

fn runtime() -> std::io::Result<tokio::runtime::Runtime> {
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
}

#[test]
fn a_stream_the_server_refuses_for_good_is_gone_and_one_it_fails_is_broken()
-> Result<(), Box<dyn std::error::Error>> {
    let runtime = runtime()?;
    let server = runtime.block_on(TestServer::start(Config::default()))?;
    let root = tempfile::tempdir()?;
    let (mut client, account) = signed_in(&runtime, &server, root.path())?;
    let handle = client.handle();
    for (n, status, expected) in [
        (702, 404, PlaybackFailure::Gone),
        (703, 410, PlaybackFailure::Gone),
        (704, 502, PlaybackFailure::Broken),
    ] {
        let attachment = Uuid::from_u128(n);
        runtime.block_on(server.set_encoded_media(EncodedMedia {
            path: format!("/attachments/{attachment}"),
            bytes: Vec::new(),
            status,
            content_range: None,
            users: [account.user().to_string()].into_iter().collect(),
            etag: None,
            ranges: false,
        }))?;
        let opened = runtime.block_on(super::streamed(
            &handle,
            account,
            MediaSource::Attachment(attachment),
        ));
        assert_eq!(opened.err(), Some(expected), "status {status}");
    }
    client.shutdown()?;
    runtime.block_on(server.shutdown())?;
    Ok(())
}

#[test]
fn shutdown_releases_a_real_poster_probe_while_its_sdk_range_is_still_held()
-> Result<(), Box<dyn std::error::Error>> {
    let runtime = runtime()?;
    let server = runtime.block_on(TestServer::start(Config::default()))?;
    let root = tempfile::tempdir()?;
    let (mut client, account) = signed_in(&runtime, &server, root.path())?;
    let handle = client.handle();
    let attachment = Uuid::from_u128(701);
    let path = format!("/attachments/{attachment}");
    runtime.block_on(server.set_encoded_media(EncodedMedia {
        path: path.clone(),
        bytes: vec![0],
        status: 206,
        content_range: Some("bytes 0-0/65536".into()),
        users: [account.user().to_string()].into_iter().collect(),
        etag: None,
        ranges: false,
    }))?;
    let mut first = runtime.block_on(server.hold_next_rest("GET", &path))?;
    let mut rest = runtime.block_on(server.hold_next_rest("GET", &path))?;
    let read = runtime.spawn(async move {
        super::streamed(&handle, account, MediaSource::Attachment(attachment)).await
    });
    runtime.block_on(first.wait_started())?;
    first.release();
    let source = runtime
        .block_on(read)?
        .map_err(|failure| format!("stream did not open: {failure:?}"))?;
    runtime.block_on(rest.wait_started())?;
    let engine = crate::playback::engine(papo_call::LocalPlayback::new());
    let probe = Arc::clone(&engine);
    let (started, reading) = mpsc::channel();
    let source = Arc::new(Observed { source, started });
    let released = Arc::downgrade(&source);
    let worker = std::thread::spawn(move || probe.probe(source, [160, 160]));
    reading.recv_timeout(Duration::from_secs(5))?;
    let (done, drained) = mpsc::channel();
    let fence = std::thread::spawn(move || {
        engine.drain();
        let _ = done.send(());
    });
    let outcome = drained.recv_timeout(Duration::from_secs(5));
    rest.release();
    fence.join().unwrap();
    assert!(worker.join().unwrap().is_err());
    outcome?;
    assert!(released.upgrade().is_none());
    client.shutdown()?;
    runtime.block_on(server.shutdown())?;
    Ok(())
}
