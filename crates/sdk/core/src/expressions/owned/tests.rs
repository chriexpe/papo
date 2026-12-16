//! FULL transaction policy tests; public acquisition/file lifetimes are covered by `owned_gifs` integration tests.

use super::*;
use crate::{
    OperationKind, OutgoingAttachment, OutgoingError, UnixMicros,
    storage_tests::{Fixture, account, address},
};
use rusqlite::{Transaction, params};

#[test]
fn owned_size_limit_is_inclusive_100_mib_and_refuses_empty_or_one_byte_over() {
    // Exercise the same admission check without allocating a 100 MiB foreign or fixture buffer.
    let maximum = 100 * 1024 * 1024;
    assert_eq!(crate::MAX_ATTACHMENT_BYTES, maximum);
    assert!(check_size(maximum).is_ok());
    assert!(matches!(
        check_size(maximum + 1),
        Err(OwnedGifError::TooLarge)
    ));
    assert!(matches!(check_size(0), Err(OwnedGifError::TooLarge)));
}

async fn owner(fixture: &Fixture) -> AccountId {
    let server = address(1);
    let owner = account(&server, 1);
    let registry = fixture.storage().registry();
    registry.add_server(server, UnixMicros(0)).await.unwrap();
    registry
        .add_account(owner, "fixture".into(), None, None, false, UnixMicros(0))
        .await
        .unwrap();
    owner
}

/// Seeds already committed metadata solely to isolate SQL reference/count transitions.
fn seed(tx: &Transaction<'_>, account: AccountId, index: u8) -> Result<Origin, OutgoingError> {
    let origin = Origin {
        account,
        gif: OwnedGif {
            id: Uuid::from_u128(u128::from(index) + 1),
            title: "fixture.gif".into(),
            size_bytes: 35,
            width: 1,
            height: 1,
            animated: false,
        },
        digest: [index; 32],
        pin: None,
        captured_session: None,
        sources: Vec::new(),
    };
    tx.execute(
        "INSERT INTO expression_media(server_id,user_id,id,digest,payload) VALUES(?1,?2,?3,?4,?5)",
        params![
            account.server().as_bytes(),
            account.user().as_bytes(),
            origin.gif.id.as_bytes(),
            origin.digest.as_slice(),
            serde_json::to_vec(&origin).unwrap()
        ],
    )?;
    Ok(origin)
}

#[test]
fn full_library_refuses_the_129th_without_aging_out_any_existing_favorite() {
    let fixture = Fixture::new();
    fixture.runtime().block_on(async {
        let account = owner(&fixture).await;
        fixture
            .storage()
            .registry()
            .writer
            .write(move |tx| -> Result<(), OwnedGifError> {
                for index in 0..128 {
                    let origin = seed(tx, account, index)?;
                    persistence::favorite(tx, &origin, true)?;
                }
                let extra = seed(tx, account, 128)?;
                assert!(matches!(
                    persistence::favorite(tx, &extra, true),
                    Err(OwnedGifError::FavoriteLimit)
                ));
                let count: i64 = tx.query_row(
                    "SELECT count(*) FROM expression_favorites WHERE kind='owned_gif'",
                    [],
                    |row| row.get(0),
                )?;
                assert_eq!(count, 128);
                let first = persistence::origin_in_tx(tx, account, Uuid::from_u128(1))?.unwrap();
                persistence::favorite(tx, &first, true)?; // Existing favorite remains idempotently admissible.
                persistence::favorite(tx, &first, false)?;
                persistence::favorite(tx, &extra, true)?;
                assert!(persistence::origin_in_tx(tx, account, first.gif.id)?.is_none());
                Ok(())
            })
            .await
            .unwrap();
    });
}

#[test]
fn provider_and_owned_recents_share_64_slots_and_only_age_out_their_own_reference() {
    let fixture = Fixture::new();
    fixture.runtime().block_on(async {
        let account = owner(&fixture).await;
        fixture
            .storage()
            .registry()
            .writer
            .write(move |tx| -> Result<(), OwnedGifError> {
                let origin = seed(tx, account, 0)?;
                persistence::favorite(tx, &origin, true)?;
                let mut attachment = OutgoingAttachment::from_bytes("fixture.gif", Vec::new());
                attachment.set_owned_gif_origin(origin.clone());
                references::confirm(tx, account, &[attachment])?;
                persistence::favorite(tx, &origin, false)?;
                assert!(persistence::origin_in_tx(tx, account, origin.gif.id)?.is_some());
                for index in 0..64 {
                    let gif = super::super::Gif {
                        id: format!("provider-{index}"),
                        url: format!("https://example.invalid/{index}.gif"),
                        page_url: format!("https://example.invalid/{index}"),
                        ..Default::default()
                    };
                    super::super::persistence::confirmed(
                        tx,
                        account,
                        &OperationKind::Message(gif.message().unwrap()),
                    )?;
                }
                let count: i64 =
                    tx.query_row("SELECT count(*) FROM expression_recent", [], |row| {
                        row.get(0)
                    })?;
                assert_eq!(count, 64);
                assert!(persistence::origin_in_tx(tx, account, origin.gif.id)?.is_none());
                let refs: i64 =
                    tx.query_row("SELECT count(*) FROM expression_media_refs", [], |row| {
                        row.get(0)
                    })?;
                assert_eq!(refs, 0);
                Ok(())
            })
            .await
            .unwrap();
    });
}

#[test]
fn recent_publication_and_reference_transfer_roll_back_together() {
    let fixture = Fixture::new();
    fixture.runtime().block_on(async {
        let account = owner(&fixture).await;
        let registry = fixture.storage().registry();
        let origin = registry
            .writer
            .write(move |tx| -> Result<Origin, OwnedGifError> {
                let origin = seed(tx, account, 0)?;
                persistence::favorite(tx, &origin, true)?;
                Ok(origin)
            })
            .await
            .unwrap();
        registry
            .writer
            .write(move |tx| -> Result<(), OwnedGifError> {
                let mut attachment = OutgoingAttachment::from_bytes("fixture.gif", Vec::new());
                attachment.set_owned_gif_origin(origin.clone());
                references::confirm(tx, account, &[attachment])?;
                persistence::favorite(tx, &origin, false)?;
                Err(OwnedGifError::Cancelled)
            })
            .await
            .unwrap_err();
        registry
            .readers
            .query(registry.path.clone(), |tx| {
                let recent: i64 =
                    tx.query_row("SELECT count(*) FROM expression_recent", [], |row| {
                        row.get(0)
                    })?;
                let favorite: i64 = tx.query_row(
                    "SELECT count(*) FROM expression_media_refs WHERE kind='favorite'",
                    [],
                    |row| row.get(0),
                )?;
                let recent_ref: i64 = tx.query_row(
                    "SELECT count(*) FROM expression_media_refs WHERE kind='recent'",
                    [],
                    |row| row.get(0),
                )?;
                assert_eq!((recent, favorite, recent_ref), (0, 1, 0));
                Ok(())
            })
            .await
            .unwrap();
    });
}

#[test]
fn persisted_marker_is_not_a_live_pin_or_permission_to_create_an_object() {
    let fixture = Fixture::new();
    fixture.runtime().block_on(async {
        let account = owner(&fixture).await;
        fixture
            .storage()
            .registry()
            .writer
            .write(move |tx| -> Result<(), OwnedGifError> {
                let mut origin = seed(tx, account, 0)?;
                origin.captured_session = Some(tokio_util::sync::CancellationToken::new());
                let serialized = serde_json::to_vec(&origin).unwrap();
                let decoded = serde_json::from_slice::<Origin>(&serialized).unwrap();
                assert!(origin.matches(&decoded));
                assert!(decoded.pin.is_none());
                assert!(decoded.captured_session.is_none());
                let mut malformed_scope: serde_json::Value =
                    serde_json::from_slice(&serialized).unwrap();
                assert_eq!(
                    malformed_scope["account"]["server"],
                    account.server().to_string()
                );
                assert_eq!(
                    malformed_scope["account"]["user"],
                    account.user().to_string()
                );
                malformed_scope["account"]["server"] = serde_json::json!("not-a-server-id");
                assert!(serde_json::from_value::<Origin>(malformed_scope).is_err());
                origin.gif.id = Uuid::from_u128(900);
                assert!(matches!(
                    persistence::install(tx, &origin),
                    Err(OutgoingError::NotFound)
                ));
                let mut malformed = serialized;
                let mut value: serde_json::Value = serde_json::from_slice(&malformed).unwrap();
                value["gif"]["size_bytes"] = serde_json::json!(crate::MAX_ATTACHMENT_BYTES + 1);
                malformed = serde_json::to_vec(&value).unwrap();
                assert!(
                    persistence::decode(account, Uuid::from_u128(1), &[0; 32], &malformed).is_err()
                );
                Ok(())
            })
            .await
            .unwrap();
    });
}

#[test]
fn a_session_holds_its_32_latest_released_gifs_and_none_once_it_stopped() {
    let account = account(&address(1), 1);
    let live = tokio_util::sync::CancellationToken::new();
    let released = Released::default();
    let origin = |id: u8, session: &tokio_util::sync::CancellationToken| Origin {
        account,
        gif: OwnedGif {
            id: Uuid::from_u128(u128::from(id)),
            title: "fixture.gif".into(),
            size_bytes: 35,
            width: 1,
            height: 1,
            animated: false,
        },
        digest: [id; 32],
        pin: None,
        captured_session: Some(session.clone()),
        sources: Vec::new(),
    };
    let held = |id: u8| released.by_id(Uuid::from_u128(u128::from(id))).is_some();
    for id in 1..=33 {
        released.hold(origin(id, &live));
    }
    assert!(!held(1), "the 33rd release pushes out the oldest");
    assert!(held(2) && held(33));
    // Releasing one again makes it the newest, so the next release pushes out another.
    released.hold(origin(2, &live));
    released.hold(origin(40, &live));
    assert!(held(2) && !held(3));
    released.forget(Uuid::from_u128(2));
    assert!(!held(2));

    let stopped = tokio_util::sync::CancellationToken::new();
    stopped.cancel();
    released.hold(origin(50, &stopped));
    assert!(!held(50), "a stopped session's capture is not held");
    released.clear();
    assert!(!held(40));
}

#[test]
fn held_releases_pin_at_most_256_mib_together_and_an_oversized_one_is_not_held() {
    const MIB: u64 = 1024 * 1024;
    let account = account(&address(1), 1);
    let live = tokio_util::sync::CancellationToken::new();
    let released = Released::default();
    let origin = |id: u8, size_bytes: u64| Origin {
        account,
        gif: OwnedGif {
            id: Uuid::from_u128(u128::from(id)),
            title: "fixture.gif".into(),
            size_bytes,
            width: 1,
            height: 1,
            animated: false,
        },
        digest: [id; 32],
        pin: None,
        captured_session: Some(live.clone()),
        sources: Vec::new(),
    };
    let held = |id: u8| released.by_id(Uuid::from_u128(u128::from(id))).is_some();
    released.hold(origin(1, 100 * MIB));
    released.hold(origin(2, 100 * MIB));
    released.hold(origin(3, 56 * MIB));
    assert!(held(1) && held(2) && held(3), "exactly 256 MiB fits");
    released.hold(origin(4, 1));
    assert!(!held(1), "one byte more pushes out the oldest");
    assert!(held(2) && held(3) && held(4));
    released.hold(origin(5, 256 * MIB + 1));
    assert!(!held(5), "a capture over the cap alone is not held");
    assert!(held(2) && held(3) && held(4), "and pushes out nothing");
    released.hold(origin(6, 256 * MIB));
    assert!(held(6) && !held(2) && !held(3) && !held(4));
}
