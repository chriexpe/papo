//! A backend refusal that accepted resources account for afterwards: the channel opens again as
//! soon as they allow it, without a reconnect. `freshness_tests` holds a refusal that they never
//! account for.

use super::{
    Evidence as Fetched, Refetch, Transition,
    tests::{DM, Evidence, Harness, RESTRICTED, snapshot, with_dm},
};
use crate::{HistoryClosedReason, HistoryError, ResourceSnapshot, Uuid};

impl Harness {
    async fn refuse(&self, channel: Uuid, reason: HistoryClosedReason) {
        super::deny(
            &self.session,
            &self.connection.client,
            &self.connection.cache,
            channel,
            None,
            reason,
            self.generation,
        )
        .await
        .unwrap();
    }

    async fn fetching(&self) -> Fetched {
        super::evidence(&self.session, Refetch::Partial).await
    }

    async fn accept_fetched(&self, snapshot: &ResourceSnapshot, evidence: Fetched) {
        let access = Transition::begin(&self.session, &self.connection, snapshot, evidence)
            .await
            .unwrap();
        self.connection.cache.replace(snapshot).await.unwrap();
        access
            .finish(&self.session, &self.connection)
            .await
            .unwrap();
    }

    async fn opens(&self, channel: Uuid) -> Result<(), HistoryError> {
        self.session
            .history
            .verified_channel(channel)
            .await
            .map(|_| ())
    }
}

#[test]
fn a_refused_conversation_that_left_the_list_opens_once_it_is_listed_again() {
    let directory = tempfile::tempdir().unwrap();
    let harness = Harness::open(&directory);
    let without = snapshot(harness.generation, Evidence::Allowed);
    let listed = with_dm(&without, false);
    harness
        .client
        .block_on(async {
            harness.accept(&listed).await.unwrap();
            harness.refuse(DM, HistoryClosedReason::NotFound).await;
            harness.accept(&without).await.unwrap();
            assert!(matches!(
                harness.opens(DM).await,
                Err(HistoryError::Unverified)
            ));

            let relisted = harness.fetching().await;
            harness.accept_fetched(&listed, relisted).await;
            assert!(harness.opens(DM).await.is_ok());
        })
        .unwrap();
    harness.finish();
}

#[test]
fn a_channel_refused_while_its_denial_was_fetched_opens_once_it_is_allowed_again() {
    let directory = tempfile::tempdir().unwrap();
    let harness = Harness::open(&directory);
    let allowed = snapshot(harness.generation, Evidence::Allowed);
    let denied = snapshot(harness.generation, Evidence::Denied);
    harness
        .client
        .block_on(async {
            harness.accept(&allowed).await.unwrap();
            let fetched_before = harness.fetching().await;
            harness
                .refuse(RESTRICTED, HistoryClosedReason::Forbidden)
                .await;
            harness.accept_fetched(&denied, fetched_before).await;

            // What was fetched before the refusal cannot say that it is over.
            harness.accept_fetched(&allowed, fetched_before).await;
            assert!(matches!(
                harness.opens(RESTRICTED).await,
                Err(HistoryError::Closed(HistoryClosedReason::Forbidden))
            ));

            let fetched_after = harness.fetching().await;
            harness.accept_fetched(&allowed, fetched_after).await;
            assert!(harness.opens(RESTRICTED).await.is_ok());
        })
        .unwrap();
    harness.finish();
}

#[test]
fn a_list_that_was_never_written_does_not_settle_a_refusal() {
    let directory = tempfile::tempdir().unwrap();
    let harness = Harness::open(&directory);
    let without = snapshot(harness.generation, Evidence::Allowed);
    let listed = with_dm(&without, false);
    harness
        .client
        .block_on(async {
            harness.accept(&listed).await.unwrap();
            harness.refuse(DM, HistoryClosedReason::NotFound).await;
            let unlisting = harness.fetching().await;
            let unwritten =
                Transition::begin(&harness.session, &harness.connection, &without, unlisting)
                    .await
                    .unwrap();
            drop(unwritten);

            // The image is still the one from before the refusal, so patching it proves nothing.
            let patched = harness.fetching().await;
            harness.accept_fetched(&listed, patched).await;
            assert!(matches!(
                harness.opens(DM).await,
                Err(HistoryError::Unverified)
            ));
        })
        .unwrap();
    harness.finish();
}
