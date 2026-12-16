//! Logical channel-open order at the residency and disk boundaries, using real SQLite.

use std::sync::{Arc, atomic::Ordering};

use super::tests::{Evidence, Harness, OPEN, RESTRICTED, poll_once, snapshot};
use crate::Session;

async fn admitted(harness: &Harness) -> Session {
    harness
        .accept(&snapshot(harness.generation, Evidence::Allowed))
        .await
        .unwrap();
    Session {
        client: harness.client.handle(),
        inner: Arc::clone(&harness.session),
    }
}

#[test]
fn slow_earlier_open_cannot_overtake_a_newer_channel_or_a_reopen() {
    let directory = tempfile::tempdir().unwrap();
    let harness = Harness::open(&directory);
    harness
        .client
        .block_on(async {
            let session = admitted(&harness).await;
            let media = &session.client.inner.media;
            let account = session.account();
            let channel = session.inner.history.verified_channel(OPEN).await.unwrap();
            let held = channel.state.lock().await;
            let mut slow = Box::pin(session.history(OPEN));
            assert!(poll_once(&mut slow).is_pending());
            let second = session.history(RESTRICTED).await.unwrap();
            drop(held);
            let first = slow.await.unwrap();
            assert!(
                first.channel.last_access.load(Ordering::Relaxed)
                    < second.channel.last_access.load(Ordering::Relaxed)
            );
            session.inner.tasks.close();
            session.inner.tasks.wait().await;
            let earlier = media.last_opened(account, OPEN).await.unwrap();
            let later = media.last_opened(account, RESTRICTED).await.unwrap();
            assert!(earlier > 0 && earlier < later);
            // Force the order in which the writer sees a rapid A-B-A sequence.
            media.opened(&session, OPEN, 5).await.unwrap();
            media.opened(&session, RESTRICTED, 4).await.unwrap();
            media.opened(&session, OPEN, 3).await.unwrap();
            assert!(
                media.last_opened(account, OPEN).await.unwrap()
                    > media.last_opened(account, RESTRICTED).await.unwrap()
            );
        })
        .unwrap();
    harness.finish();

    let reopened = Harness::open(&directory);
    reopened
        .client
        .block_on(async {
            let session = admitted(&reopened).await;
            let media = &session.client.inner.media;
            let account = session.account();
            let previous = media.last_opened(account, OPEN).await.unwrap();
            assert!(previous > 0);
            session.history(RESTRICTED).await.unwrap();
            session.inner.tasks.close();
            session.inner.tasks.wait().await;
            assert!(media.last_opened(account, RESTRICTED).await.unwrap() > previous);
        })
        .unwrap();
    reopened.finish();
}

#[test]
fn cancelled_open_and_late_removed_session_write_leave_no_retention_row() {
    let directory = tempfile::tempdir().unwrap();
    let harness = Harness::open(&directory);
    harness
        .client
        .block_on(async {
            let session = admitted(&harness).await;
            let media = &session.client.inner.media;
            let account = session.account();
            let channel = session.inner.history.verified_channel(OPEN).await.unwrap();
            let held = channel.state.lock().await;
            let mut cancelled = Box::pin(session.history(OPEN));
            assert!(poll_once(&mut cancelled).is_pending());
            drop(cancelled);
            drop(held);
            session.inner.tasks.close();
            session.inner.tasks.wait().await;
            assert_eq!(channel.last_access.load(Ordering::Relaxed), 0);
            assert_eq!(media.last_opened(account, OPEN).await.unwrap(), 0);

            media.opened(&session, OPEN, 2).await.unwrap();
            let delayed = media.opened(&session, OPEN, 3);
            session.inner.stop().await;
            media.remove_account(account).await.unwrap();
            delayed.await.unwrap();
            assert_eq!(media.last_opened(account, OPEN).await.unwrap(), 0);
        })
        .unwrap();
    harness.finish();
}

#[test]
fn dropping_the_last_waiter_during_commit_preserves_publication_and_durable_state() {
    use crate::history::{cache_fixture, fetch, merge::Ticket};
    let directory = tempfile::tempdir().unwrap();
    let harness = Harness::open(&directory);
    harness
        .client
        .block_on(async {
            let session = admitted(&harness).await;
            let history = session.history(OPEN).await.unwrap();
            let epoch = session.inner.epochs.current();
            let connection = history.connection().await.unwrap();
            let ticket = Ticket {
                channel: *OPEN.as_bytes(),
                generation: epoch.generation.get(),
                revision: 0,
                cursor: None,
                order: crate::HistoryOrder::Desc,
                limit: 30,
            };
            let mut message = cache_fixture::message(1);
            message.channel_id = Some(OPEN.to_string());
            let response = papo_api::wire::MessageListResponse {
                channel_id: Some(OPEN.to_string()),
                messages: Some(vec![message]),
                has_more: Some(false),
            };
            let pending = session.inner.history.unscoped.request(epoch.generation);
            let (waiters, guard) = tokio::sync::watch::channel(None);
            let cache = Arc::clone(&connection.cache);
            let (entered, waiting) = tokio::sync::oneshot::channel();
            let (release, blocked) = std::sync::mpsc::channel::<()>();
            let stall = tokio::spawn(async move {
                cache
                    .history_transaction(epoch.generation, move |_| {
                        entered.send(()).unwrap();
                        blocked.recv().unwrap();
                        Ok(())
                    })
                    .await
            });
            waiting.await.unwrap();
            let mut commit = Box::pin(fetch::admit_page(
                &history,
                &connection,
                ticket,
                Some(&waiters),
                &epoch,
                pending,
                response,
            ));
            assert!(poll_once(&mut commit).is_pending());
            assert!(history.channel.state.try_lock().is_err());
            drop(guard);
            release.send(()).unwrap();
            stall.await.unwrap().unwrap();
            let (page, _) = commit.await.unwrap();
            let snapshot = history.subscribe().await.unwrap().snapshot;
            assert!(Arc::ptr_eq(&snapshot.messages[0], &page.messages[0]));
            let restored =
                cache_fixture::open(&connection.cache, OPEN.as_u128(), epoch.generation.get())
                    .await;
            assert_eq!(restored.model.order.len(), 1);
        })
        .unwrap();
    harness.finish();
}

#[test]
fn cached_page_uses_committed_rows_when_reconnect_interrupted_their_publication() {
    use crate::history::cache_fixture;
    let directory = tempfile::tempdir().unwrap();
    let harness = Harness::open(&directory);
    harness
        .client
        .block_on(async {
            let session = admitted(&harness).await;
            let history = session.history(OPEN).await.unwrap();
            let generation = session.generation();
            let mut state = history.channel.state.lock().await;
            let mut message = cache_fixture::message(1);
            message.channel_id = Some(OPEN.to_string());
            let revision = state.model.next_revision().unwrap();
            state
                .model
                .live_message(&message, generation.get(), revision)
                .unwrap();
            state
                .persist(
                    &harness.connection.cache,
                    *OPEN.as_bytes(),
                    &session.inner.epochs.current(),
                )
                .await
                .unwrap();
            // The previous epoch ended between commit and publication. The held snapshot
            // has no payload for this row, but the next admitted reader must still see it.
            drop(state);
            assert!(
                history
                    .subscribe()
                    .await
                    .unwrap()
                    .snapshot
                    .messages
                    .is_empty()
            );
            let page = history
                .cached_page(&papo_api::HistoryQuery::default())
                .await
                .unwrap();
            assert_eq!(page.messages.len(), 1);
            assert_eq!(page.messages[0].id, message.id);
        })
        .unwrap();
    harness.finish();
}
