//! Real SDK picture reads, broadcasts and session replacement in the headless shell.

use std::sync::{Arc, mpsc};
use std::time::Duration;

use papo_sdk::secret::test_store::ScriptedSecretStore;
use papo_sdk::{
    AuthService, Client, ClientConfig, ConnectionState, DataRoot, LoginRequest, MediaSource,
    RegisterRequest, Session, UnixMicros, Uuid,
};
use papo_test_server::{Config, EncodedMedia, TestServer};
use rune::Runtime;

use super::{Shell, app};
use crate::avatar_photos::AvatarOwner;
use crate::sdk_bridge::{Callback, Post, Updates};

struct Mailbox(mpsc::Sender<Callback<Shell>>);
impl Post<Shell> for Mailbox {
    fn post(&self, callback: Callback<Shell>) {
        let _ = self.0.send(callback);
    }
}

#[track_caller]
fn deliver(ui: &mut Runtime<Shell>, rx: &mpsc::Receiver<Callback<Shell>>) {
    let update = rx.recv_timeout(Duration::from_secs(5)).unwrap();
    ui.update(move |shell, tx| {
        update(shell, tx);
    });
}

async fn sign_in(auth: &AuthService) -> Session {
    let session = auth
        .login(
            LoginRequest {
                username: "pictures".into(),
                password: "Aqwertyuiopasdfgh!".into(),
            },
            UnixMicros(0),
        )
        .await
        .unwrap();
    let mut status = session.subscribe_connection();
    tokio::time::timeout(
        Duration::from_secs(5),
        status.wait_for(|status| status.state == ConnectionState::Online),
    )
    .await
    .unwrap()
    .unwrap();
    session
}

fn picture_session() -> (
    tokio::runtime::Runtime,
    TestServer,
    tempfile::TempDir,
    Client,
    Session,
) {
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .unwrap();
    let server = runtime
        .block_on(TestServer::start(Config::default()))
        .unwrap();
    let profile = tempfile::tempdir().unwrap();
    let client = Client::open(
        DataRoot::new(profile.path()),
        Arc::new(ScriptedSecretStore::default()),
        ClientConfig {
            insecure_loopback: true,
            ..ClientConfig::default()
        },
    )
    .unwrap();
    let handle = client.handle();
    let server_id = runtime
        .block_on(handle.add_server(&server.base_url(), UnixMicros(0)))
        .unwrap()
        .id;
    let auth = handle.auth(server_id).unwrap();
    runtime
        .block_on(auth.register(RegisterRequest {
            username: "pictures".into(),
            password: "Aqwertyuiopasdfgh!".into(),
        }))
        .unwrap();
    let session = runtime.block_on(sign_in(&auth));
    (runtime, server, profile, client, session)
}

#[test]
fn a_no_store_gallery_photo_decodes_inline_in_one_request() {
    use crate::media_store::{MediaKey, MediaStore, Want};
    use crate::shell::media_jobs::{Read, read};
    use papo_sdk_ui::{MediaBox, MediaFit};

    let (runtime, server, _profile, mut client, session) = picture_session();
    let embed = Uuid::from_u128(11);
    let picture = Uuid::from_u128(12);
    let key = MediaKey::gallery(session.account(), embed, picture);
    let source = MediaSource::EmbedPicture { embed, picture };
    let mut bytes = std::io::Cursor::new(Vec::new());
    image::DynamicImage::new_rgb8(96, 128)
        .write_to(&mut bytes, image::ImageFormat::WebP)
        .unwrap();
    runtime
        .block_on(server.set_encoded_media(EncodedMedia {
            path: format!("/embeds/{embed}/pictures/{picture}"),
            bytes: bytes.into_inner(),
            users: std::collections::BTreeSet::default(),
            etag: None,
            status: 200,
            content_range: None,
            ranges: false,
        }))
        .unwrap();
    let mut store = MediaStore::default();
    let want = Want {
        key,
        thumbnail: false,
        gif: false,
        hidden: false,
        scale: 1.0,
        drawn: MediaBox {
            width_pt: 48.0,
            height_pt: 64.0,
            fit: MediaFit::Fill,
        },
        box_pt: 64.0,
        box_px: 64.0,
    };
    let job = store.want([want])[0];
    let images = rune::ImageCache::new(Arc::new(|| {}));
    let (_cancel, cancelled) = tokio::sync::watch::channel(false);
    let outcome = runtime.block_on(read(
        &client.handle(),
        job,
        source.clone(),
        &images,
        1.0,
        cancelled,
        &crate::shell::picture_pace::Pace::default(),
    ));
    let Read::Decoded(Some(image), _) = outcome else {
        panic!("a gallery response must reach the decoder without a disk read");
    };
    assert_eq!(image.size(), Some([48, 64]));
    assert_eq!(store.landed(job, Some(image), 0), []);
    assert_eq!(store.want([want]), []);
    assert!(store.view().get(key).unwrap().picture(false).is_some());
    assert!(runtime.block_on(session.media().cached(source)).is_err());
    assert_eq!(runtime.block_on(server.take_media_observations()).len(), 1);
    assert_eq!(store.want([]), []);
    assert!(store.view().get(key).is_none());
    assert_eq!(store.want([want]), [job]);
    client.shutdown().unwrap();
    runtime.block_on(server.shutdown()).unwrap();
}

#[test]
fn replacement_session_receives_its_own_changes_after_late_callbacks() {
    let (runtime, server, _profile, mut client, old) = picture_session();
    let handle = client.handle();
    let server_id = old.account().server();
    let account = old.account();
    let (tx, rx) = mpsc::channel();
    let watch = runtime.spawn(super::super::avatar_reads::watch(
        handle.clone(),
        Updates::for_test(Arc::new(Mailbox(tx))),
    ));
    let mut ui = app();
    deliver(&mut ui, &rx);
    let whose = (account, AvatarOwner::User(account.user()));
    let other = (account, AvatarOwner::Webhook(Uuid::nil()));
    let old_ticket = ui.state.pictures.ask_avatar(&whose).unwrap().0;
    ui.state.pictures.ask_avatar(&other);
    let avatar = MediaSource::UserAvatar {
        user: account.user(),
    };
    runtime
        .block_on(server.set_encoded_media(EncodedMedia {
            path: format!("/users/{}/avatar", account.user()),
            bytes: vec![1, 2, 3],
            users: std::collections::BTreeSet::default(),
            etag: None,
            status: 200,
            content_range: None,
            ranges: false,
        }))
        .unwrap();
    runtime.block_on(old.media().fetch(avatar.clone())).unwrap();
    // Leave the old read's UI callback queued while the same saved identity is reinstalled.
    runtime.block_on(handle.remove_account(account)).unwrap();
    let next = runtime.block_on(sign_in(&handle.auth(server_id).unwrap()));
    assert!(old.is_closed());
    assert_eq!(next.account(), account);
    while ui.state.pictures.session(account).is_none() {
        deliver(&mut ui, &rx);
    }
    assert_eq!(ui.state.pictures.changed(account, None), []);
    let ticket = ui.state.pictures.ask_avatar(&whose).unwrap().0;
    let other_ticket = ui.state.pictures.ask_avatar(&other).unwrap().0;
    ui.state
        .pictures
        .landed_avatar(&whose, old_ticket, Err(papo_sdk::MediaError::Unavailable));
    assert_eq!(ui.state.pictures.retry(account), []);
    let mut changed = next.media().changed_sources();
    runtime
        .block_on(next.media().fetch(avatar.clone()))
        .unwrap();
    runtime.block_on(async {
        tokio::time::timeout(Duration::from_secs(5), async {
            while changed.recv().await.unwrap() != avatar {}
        })
        .await
        .expect("the replacement session published the new avatar grant");
    });
    deliver(&mut ui, &rx);
    ui.state
        .pictures
        .landed_avatar(&whose, ticket, Err(papo_sdk::MediaError::Unavailable));
    ui.state
        .pictures
        .landed_avatar(&other, other_ticket, Err(papo_sdk::MediaError::Unavailable));
    assert_eq!(ui.state.pictures.retry(account), [other.1]);
    watch.abort();
    client.shutdown().unwrap();
    runtime.block_on(server.shutdown()).unwrap();
}
