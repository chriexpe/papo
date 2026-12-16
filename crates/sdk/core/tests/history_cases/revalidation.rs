//! Shared refresh outcomes, cancellation and admission over the real loopback history route.

use super::{CHANNEL, Fixture, Result, channel, config, recipe, signed_in};
use papo_api::HistoryQuery;
use papo_sdk::{ClientError, HistoryClosedReason, HistoryError, HistorySource};
use std::sync::Arc;

#[test]
fn identical_refreshes_share_one_exhausted_retry_budget_and_the_same_error() -> Result {
    let fixture = Fixture::new(config(0))?;
    fixture.run(async {
        let session = signed_in(&fixture, "shared-failure").await?;
        fixture.server().seed_history(recipe(6)).await?;
        let history = session.history(channel()).await?;
        let server = fixture.server();
        let before = server.read_request_counts().await.history_pages;
        let path = format!("/channels/{CHANNEL}/messages");
        for _ in 0..3 {
            server.fail_next_rest("GET", &path, 500).await?;
        }
        let query = HistoryQuery::default();
        let mut guards: Vec<_> = (0..8)
            .map(|_| history.revalidate(&query).unwrap())
            .collect();
        let error = guards[0].outcome().await.unwrap().err().unwrap();
        assert!(matches!(
            &*error,
            HistoryError::Session(ClientError::Api(
                papo_api::Error::Problem { status: 500, .. }
                    | papo_api::Error::Http { status: 500 }
            ))
        ));
        for guard in &mut guards[1..] {
            let shared = guard.outcome().await.unwrap().err().unwrap();
            assert!(Arc::ptr_eq(&shared, &error));
        }
        assert_eq!(server.read_request_counts().await.history_pages - before, 3);
        // A fresh request after failure gets a new budget.
        let mut retry = history.revalidate(&query).unwrap();
        assert_eq!(retry.outcome().await.unwrap()?.messages.len(), 6);
        assert_eq!(server.read_request_counts().await.history_pages - before, 4);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn dropping_the_first_window_keeps_the_shared_request_and_canonical_payloads() -> Result {
    let fixture = Fixture::new(config(0))?;
    fixture.run(async {
        let session = signed_in(&fixture, "shared-success").await?;
        fixture.server().seed_history(recipe(6)).await?;
        let history = session.history(channel()).await?;
        let server = fixture.server();
        let before = server.read_request_counts().await.history_pages;
        let path = format!("/channels/{CHANNEL}/messages");
        let mut hold = server.hold_next_rest("GET", &path).await?;
        let query = HistoryQuery::default();
        let first = history.revalidate(&query).unwrap();
        hold.wait_started().await?;
        let mut second = history.revalidate(&query).unwrap();
        let mut third = history.revalidate(&query).unwrap();
        drop(first);
        // Cancelling just the wait preserves the guard for a later poll.
        tokio::select! {
            biased;
            _ = second.outcome() => panic!("held response completed"),
            () = std::future::ready(()) => {}
        }
        hold.release();
        let page = second.outcome().await.unwrap()?;
        assert!(second.outcome().await.is_none());
        assert_eq!(page.source, HistorySource::Server);
        assert!(Arc::ptr_eq(&page, &third.outcome().await.unwrap()?));
        assert_eq!(server.read_request_counts().await.history_pages - before, 1);
        let cached = history.cached_page(&query).await?;
        let snapshot = history.subscribe().await?.snapshot;
        assert_eq!(cached.messages.len(), 6);
        for ((server, cached), published) in page
            .messages
            .iter()
            .zip(&cached.messages)
            .zip(snapshot.messages.iter().rev())
        {
            assert!(Arc::ptr_eq(server, cached));
            assert!(Arc::ptr_eq(cached, published));
        }
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn last_waiter_cancellation_allows_replacement_without_releasing_the_old_request() -> Result {
    let fixture = Fixture::new(config(0))?;
    fixture.run(async {
        let session = signed_in(&fixture, "cancel-refresh").await?;
        fixture.server().seed_history(recipe(6)).await?;
        let history = session.history(channel()).await?;
        let server = fixture.server();
        let before = server.read_request_counts().await.history_pages;
        let path = format!("/channels/{CHANNEL}/messages");
        let mut hold = server.hold_next_rest("GET", &path).await?;
        let query = HistoryQuery::default();
        let first = history.revalidate(&query).unwrap();
        hold.wait_started().await?;
        drop(first);
        let mut replacement = history.revalidate(&query).unwrap();
        assert_eq!(replacement.outcome().await.unwrap()?.messages.len(), 6);
        assert_eq!(server.read_request_counts().await.history_pages - before, 2);
        hold.release();
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn account_removal_revokes_a_completed_but_undelivered_shared_page() -> Result {
    let fixture = Fixture::new(config(0))?;
    fixture.run(async {
        let session = signed_in(&fixture, "removed-refresh").await?;
        fixture.server().seed_history(recipe(6)).await?;
        let history = session.history(channel()).await?;
        let path = format!("/channels/{CHANNEL}/messages");
        let mut hold = fixture.server().hold_next_rest("GET", &path).await?;
        let query = HistoryQuery::default();
        let mut first = history.revalidate(&query).unwrap();
        hold.wait_started().await?;
        let mut delayed = history.revalidate(&query).unwrap();
        hold.release();
        assert_eq!(first.outcome().await.unwrap()?.messages.len(), 6);
        fixture
            .client()
            .handle()
            .remove_account(session.account())
            .await?;
        let error = delayed.outcome().await.unwrap().err().unwrap();
        assert!(matches!(
            &*error,
            HistoryError::Closed(HistoryClosedReason::AccountClosed)
        ));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}
