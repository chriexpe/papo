//! Delayed history responses must only widen the window that requested them, in its epoch.

use super::{Fixture, Generation, HistoryUpdate, TimelineError, message};
use papo_sdk::{HistoryPage, HistorySource};
use std::sync::{
    Arc,
    atomic::{AtomicUsize, Ordering},
};

fn response(generation: Generation, index: u128) -> HistoryPage {
    HistoryPage {
        generation,
        messages: vec![message(index)],
        next_cursor: message(index).cursor(),
        source: HistorySource::Server,
        stale: false,
        has_more: false,
        gap: None,
    }
}

fn count_rows(fixture: &mut Fixture) -> Arc<AtomicUsize> {
    let calls = Arc::new(AtomicUsize::new(0));
    fixture.config.offset_provider = Arc::new({
        let calls = Arc::clone(&calls);
        move |_| {
            calls.fetch_add(1, Ordering::Relaxed);
            crate::UtcOffset::default()
        }
    });
    calls
}

#[test]
fn a_delayed_page_cannot_extend_the_next_generation_or_swallow_its_reset() {
    let mut fixture = Fixture::new();
    let old = response(Generation::for_test(fixture.source.generation), 10);
    fixture.source.generation += 1;
    fixture.source.version += 1;
    fixture
        .raw
        .send_replace(HistoryUpdate::Reset(fixture.source.snapshot()));
    for view in &mut fixture.views {
        let state = &mut view.state;
        let before = (state.bounds.lower, state.bounds.upper);
        assert!(matches!(
            state.refresh_with_page(&fixture.config, Some(&old), None),
            Err(TimelineError::StaleSnapshot)
        ));
        state.refresh(&fixture.config).unwrap();
        assert_eq!(before, (state.bounds.lower, state.bounds.upper));
        assert_eq!(
            state.publisher.generation,
            Generation::for_test(fixture.source.generation)
        );
        view.record();
        assert_eq!(view.fast.resets, 1);
    }
}

#[test]
fn reconciliation_projects_once_when_a_page_extends_the_window_and_never_for_unchanged_rows() {
    let mut fixture = Fixture::new();
    let calls = count_rows(&mut fixture);
    let state = &mut fixture.views[1].state;
    let generation = state.raw.generation;
    let version = state.publisher.version;
    let existing = response(generation, 14);
    state
        .refresh_with_page(&fixture.config, Some(&existing), None)
        .unwrap();
    assert_eq!(state.publisher.version, version);
    let mut metadata = (*state.raw).clone();
    metadata.version += 1;
    fixture
        .raw
        .send_replace(HistoryUpdate::Reset(Arc::new(metadata)));
    state
        .refresh_with_page(&fixture.config, Some(&existing), None)
        .unwrap();
    assert_eq!(state.publisher.version, version + 1);
    let mut other_channel = (**fixture.reading.borrow()).clone();
    other_channel.version += 1;
    fixture.reading.send_replace(Arc::new(other_channel));
    state.refresh(&fixture.config).unwrap();
    assert_eq!(calls.load(Ordering::Relaxed), 0);

    fixture.source.version = state.raw.version + 1;
    fixture.source.edit(14);
    fixture
        .raw
        .send_replace(HistoryUpdate::Reset(fixture.source.snapshot()));
    let older = response(generation, 12);
    state
        .refresh_with_page(&fixture.config, Some(&older), None)
        .unwrap();
    assert_eq!(state.publisher.version, version + 3);
    assert_eq!(calls.load(Ordering::Relaxed), 4);
}

#[test]
fn initial_projection_includes_a_queued_echo_without_visiting_each_row_twice() {
    use super::{CHANNEL, TimelineItem, Uuid, WindowState};
    use papo_sdk::{
        HistorySubscription, Operation, OperationKind, OperationState, OutgoingSnapshot,
    };
    use tokio::sync::watch;

    let mut fixture = Fixture::new();
    let calls = count_rows(&mut fixture);
    let local = Uuid::from_u128(42);
    let (_sender, outgoing) = watch::channel(Arc::new(OutgoingSnapshot {
        account: None,
        version: 1,
        operations: vec![Arc::new(Operation {
            id: local,
            channel_id: CHANNEL,
            kind: Arc::new(OperationKind::Message(papo_sdk::OutgoingMessage::default())),
            state: OperationState::Queued,
            attempts: 0,
            depends_on: None,
            failure: None,
            message_id: None,
            history_projected: false,
            message: None,
            created_at_us: 0,
        })],
        upload_progress: None,
        fault: None,
    }));
    let HistoryUpdate::Reset(snapshot) = fixture.raw.borrow().clone() else {
        panic!("fixture must be open");
    };
    let mut state = WindowState::new(
        HistorySubscription {
            snapshot,
            updates: fixture.raw.subscribe(),
        },
        fixture.reading.subscribe(),
        vec![message(17).cursor().unwrap()],
        true,
        None,
        CHANNEL,
        None,
        Some(outgoing),
        &fixture.config,
    )
    .unwrap();
    state.refresh(&fixture.config).unwrap();
    assert_eq!(calls.load(Ordering::Relaxed), 4);
    assert!(state.publisher.items.iter().any(|item| {
        matches!(item.as_ref(), TimelineItem::LocalEcho { id, .. } if *id == local)
    }));
}
