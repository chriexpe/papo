//! The SDK's side of any GIF's star (`docs/design.md` §16.4), against a real SDK and test
//! server: starring an uploaded or relayed GIF keeps a copy the SDK then reports as saved,
//! unstarring takes it out, starring it again by that copy keeps the same one, and picking the
//! copy queues it as an attachment.

use std::sync::Arc;
use std::time::Duration;

use papo_sdk::secret::test_store::ScriptedSecretStore;
use papo_sdk::{
    Client, ClientConfig, ConnectionState, DataRoot, LibraryGif, LoginRequest, MediaSource,
    OperationKind, OwnedGifSource, RegisterRequest, Session, UnixMicros, Uuid,
};
use papo_sdk_ui::OwnedGifCandidate;
use papo_test_server::{Config, EncodedMedia, TestServer};

use super::{ATTACHMENT, KLIPY_EMBED, REVISION};
use crate::favorite_gifs::{FavoriteGif, SourceKey};
use crate::shell::draft_writes::queue_message;
use crate::shell::owned_gifs::{owned_gif_message, saved_copies, write_favorite};

/// The bytes of a one-pixel GIF.
const ONE_PIXEL_GIF: [u8; 35] = [
    b'G', b'I', b'F', b'8', b'9', b'a', 1, 0, 1, 0, 0x80, 0, 0, 7, 0, 0, 255, 255, 255, 0x2c, 0, 0,
    0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 0x01, 0, 0x3b,
];
/// The same GIF in base64, as the server relays an embed's picture.
const ONE_PIXEL_GIF_BASE64: &str = "R0lGODlhAQABAIAAAAcAAP///ywAAAAAAQABAAACAkQBADs=";

/// A signed-in session on a loopback server, and a text channel of it; the client and server
/// stay alive while the returned values are held.
fn signed_in(
    runtime: &tokio::runtime::Runtime,
) -> (TestServer, tempfile::TempDir, Client, Session, Uuid) {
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
    let (session, channel) = runtime.block_on(async {
        let server_id = handle
            .add_server(&server.base_url(), UnixMicros(0))
            .await
            .unwrap()
            .id;
        let auth = handle.auth(server_id).unwrap();
        let credentials = || ("gifkeeper".to_owned(), "Aqwertyuiopasdfgh!".to_owned());
        let (username, password) = credentials();
        auth.register(RegisterRequest { username, password })
            .await
            .unwrap();
        let channel = server
            .create_channel("gifs")
            .await
            .unwrap()
            .id
            .unwrap()
            .parse()
            .unwrap();
        let (username, password) = credentials();
        let session = auth
            .login(LoginRequest { username, password }, UnixMicros(0))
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
        (session, channel)
    });
    (server, profile, client, session, channel)
}

/// The server serves `source`'s GIF to `session`'s user: an attachment's bytes, or an embed
/// with its relayed picture.
async fn serve(server: &TestServer, session: &Session, source: &OwnedGifSource) {
    let (path, bytes, ranges) = match source {
        OwnedGifSource::Attachment(id) => {
            (format!("/attachments/{id}"), ONE_PIXEL_GIF.to_vec(), true)
        }
        OwnedGifSource::EmbedImage { embed, .. } => {
            let relayed = serde_json::json!({
                "id": embed.to_string(),
                "source_type": "link",
                "fetch_method": "gif",
                "image": { "mime_type": "image/gif", "width": 1, "height": 1 },
                "image_data": ONE_PIXEL_GIF_BASE64,
            });
            (
                format!("/embeds/{embed}"),
                serde_json::to_vec(&relayed).unwrap(),
                false,
            )
        }
    };
    server
        .set_encoded_media(EncodedMedia {
            path,
            bytes,
            users: [session.account().user().to_string()].into(),
            etag: None,
            status: 200,
            content_range: None,
            ranges,
        })
        .await
        .unwrap();
}

/// What the SDK keeps of `session`'s own favorite copies.
async fn own_favorites(session: &Session) -> Vec<Uuid> {
    let library = session.expressions().snapshot().await.unwrap();
    library
        .favorites
        .iter()
        .filter_map(|gif| match gif {
            LibraryGif::Owned(gif) => Some(gif.id),
            LibraryGif::Provider(_) => None,
        })
        .collect()
}

#[test]
fn starring_an_uploaded_or_relayed_gif_keeps_a_copy_and_unstarring_takes_it_out() {
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .unwrap();
    let (server, _profile, client, session, _channel) = signed_in(&runtime);
    let sources = [
        OwnedGifSource::Attachment(Uuid::from_u128(ATTACHMENT)),
        OwnedGifSource::EmbedImage {
            embed: Uuid::from_u128(KLIPY_EMBED),
            revision: REVISION.to_owned(),
        },
    ];
    runtime.block_on(async {
        for source in sources {
            serve(&server, &session, &source).await;
            let gif = FavoriteGif::Candidate(OwnedGifCandidate {
                source: source.clone(),
                title: "Dancing cat".to_owned(),
            });
            let key = SourceKey(source.clone());
            assert_eq!(
                saved_copies(&session, std::slice::from_ref(&key)).await,
                [None]
            );
            let copy = write_favorite(&session, gif.clone(), true)
                .await
                .unwrap()
                .expect("starring keeps a copy");
            assert_eq!(
                saved_copies(&session, std::slice::from_ref(&key)).await,
                [Some(copy.id)]
            );
            assert!(
                session
                    .media()
                    .cached(MediaSource::OwnedGif(copy.id))
                    .await
                    .is_ok(),
                "its picker tile reads the copy"
            );
            assert_eq!(own_favorites(&session).await, [copy.id]);
            assert_eq!(
                write_favorite(&session, gif.clone(), false).await.unwrap(),
                None
            );
            assert_eq!(
                saved_copies(&session, std::slice::from_ref(&key)).await,
                [None]
            );
            assert_eq!(own_favorites(&session).await, Vec::<Uuid>::new());
            // Starred again by the copy the SDK named: the same copy, no new file.
            let FavoriteGif::Candidate(from) = gif else {
                unreachable!()
            };
            let again = FavoriteGif::Copy { id: copy.id, from };
            assert_eq!(
                write_favorite(&session, again.clone(), true).await.unwrap(),
                None
            );
            assert_eq!(own_favorites(&session).await, [copy.id]);
            assert_eq!(write_favorite(&session, again, false).await.unwrap(), None);
        }
    });
    drop(session);
    drop(client);
    drop(server);
}

#[test]
fn picking_an_own_favorite_queues_the_copy_as_an_attachment() {
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .unwrap();
    let (server, _profile, client, session, channel) = signed_in(&runtime);
    let source = OwnedGifSource::Attachment(Uuid::from_u128(ATTACHMENT));
    runtime.block_on(async {
        serve(&server, &session, &source).await;
        let gif = FavoriteGif::Candidate(OwnedGifCandidate {
            source,
            title: "wave.gif".to_owned(),
        });
        let copy = write_favorite(&session, gif, true).await.unwrap().unwrap();
        let message = owned_gif_message(&session, copy.id).await.unwrap();
        assert!(message.content.is_empty(), "the copy alone, no link");
        assert_eq!(message.attachments.len(), 1);
        let local = Uuid::from_u128(0x5e17);
        queue_message(&session, channel, local, message)
            .await
            .unwrap();
        let outgoing = session.outgoing().subscribe().await.unwrap();
        let queued = outgoing
            .borrow()
            .operations
            .iter()
            .find(|operation| operation.id == local)
            .cloned()
            .expect("queued");
        let OperationKind::Message(sent) = queued.kind.as_ref() else {
            panic!("a message");
        };
        assert_eq!(sent.attachments.len(), 1);
    });
    drop(session);
    drop(client);
    drop(server);
}
