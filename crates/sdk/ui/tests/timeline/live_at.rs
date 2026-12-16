//! Windows opened at a saved reading position's anchor (`live_at`, `focused_at`), over real
//! loopback TCP. Echo replacement and focused-window paging are covered in `outgoing.rs` and
//! `timeline.rs`; here only what opening by ID adds.

use super::support::{CHANNEL, Fixture, Result, channel, config, ids, online, until};
use papo_sdk::{
    Message, OperationKind, OutgoingMessage, ReadingPosition, Session, UnixMicros, Uuid,
};
use papo_sdk_ui::{Timeline, TimelineDirection, TimelineError, TimelineItem, TimelineSubscription};

fn id(message: &Message) -> Result<Uuid> {
    Ok(Uuid::parse_str(
        message.id.as_deref().ok_or("fixture id missing")?,
    )?)
}

fn id_range(messages: &[Message]) -> Result<Vec<Uuid>> {
    messages.iter().map(id).collect()
}

/// Caches the whole channel, as reading back through it does.
async fn cache_everything(session: &Session) -> Result {
    let reader = Timeline::live(session.clone(), channel(), config()).await?;
    while reader.paginate(TimelineDirection::Older).await?.has_more {}
    Ok(())
}

fn message_path() -> String {
    format!("/channels/{}/messages", channel())
}

fn echoes(state: &TimelineSubscription, local: Uuid) -> usize {
    state
        .items
        .iter()
        .filter(|item| matches!(item.as_ref(), TimelineItem::LocalEcho { id, .. } if *id == local))
        .count()
}

#[test]
fn live_at_reaches_back_to_a_cached_anchor_and_still_follows_new_messages() -> Result {
    let fixture = Fixture::new(40, vec![])?;
    fixture.run(async {
        let session = fixture.signed_in("timeline-live-at").await?;
        cache_everything(&session).await?;

        // Messages 7 to 13 share one timestamp: the anchor sits inside the tie, and the page
        // older than it crosses the tie's edge.
        let anchor = id(&fixture.messages[10])?;
        let timeline = Timeline::live_at(session.clone(), channel(), anchor, config()).await?;
        let mut subscription = timeline.subscribe()?;
        // One page (four) older than the anchor, through the newest, nothing skipped.
        let expected = id_range(&fixture.messages[6..])?;
        assert_eq!(ids(&subscription), expected);

        let arrival = Uuid::parse_str("90000000-0000-4000-8000-000000000002")?;
        fixture
            .server()
            .publish_message(Message {
                id: Some(arrival.to_string()),
                channel_id: Some(CHANNEL.into()),
                author_id: fixture.messages[0].author_id.clone(),
                content: Some(String::new()),
                created_at: Some("2026-01-01T00:00:02.123456Z".into()),
                ..Message::default()
            })
            .await?;
        until(&mut subscription, |state| {
            ids(state).last() == Some(&arrival)
        })
        .await?;
        assert_eq!(ids(&subscription).first(), expected.first());

        // A local echo joins once, as in a window opened live.
        let local = Uuid::from_u128(0xd000_0000_0000_4000_8000_0000_0000_0007);
        session
            .outgoing()
            .enqueue(
                channel(),
                local,
                OperationKind::Message(OutgoingMessage {
                    content: "echo".into(),
                    ..Default::default()
                }),
                UnixMicros(0),
            )
            .await?;
        until(&mut subscription, |state| echoes(state, local) > 0).await?;
        assert_eq!(echoes(&subscription, local), 1);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn a_cached_anchor_past_the_live_reach_opens_in_a_bounded_neighborhood() -> Result {
    let fixture = Fixture::new(120, vec![])?;
    fixture.run(async {
        let session = fixture.signed_in("live-at-reach").await?;
        cache_everything(&session).await?;

        // Twenty pages of four: an anchor with 79 newer cached messages is the farthest reach.
        let farthest = id(&fixture.messages[40])?;
        let timeline = Timeline::live_at(session.clone(), channel(), farthest, config()).await?;
        assert_eq!(
            ids(&timeline.subscribe()?),
            id_range(&fixture.messages[36..])?
        );

        // One message further back is still cached and restorable, but not live.
        let beyond = id(&fixture.messages[39])?;
        let opened = Timeline::live_at(session.clone(), channel(), beyond, config()).await;
        assert!(matches!(opened, Err(TimelineError::AnchorTooFar)));
        let focused = Timeline::focused_at(session, channel(), beyond, config()).await?;
        let neighborhood = ids(&focused.subscribe()?);
        assert!(neighborhood.contains(&beyond));
        // The anchor and a page either side, never the 80 messages up to the newest.
        assert!(neighborhood.len() <= 2 * usize::from(config().page_size) + 1);
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn an_unknown_anchor_is_missing_and_a_deleted_one_says_so() -> Result {
    let fixture = Fixture::new(40, vec![])?;
    fixture.run(async {
        let session = fixture.signed_in("live-at-missing").await?;
        // Only the newest page is cached.
        let reader = Timeline::live(session.clone(), channel(), config()).await?;
        let mut newest = reader.subscribe()?;

        // There is no GET-by-ID route: an uncached anchor cannot be found, however close.
        let uncached = id(&fixture.messages[5])?;
        let unknown = Uuid::from_u128(7);
        for anchor in [uncached, unknown] {
            let live = Timeline::live_at(session.clone(), channel(), anchor, config()).await;
            assert!(matches!(live, Err(TimelineError::FocusMissing)));
            let focused = Timeline::focused_at(session.clone(), channel(), anchor, config()).await;
            assert!(matches!(focused, Err(TimelineError::FocusMissing)));
        }

        let deleted = id(&fixture.messages[38])?;
        assert!(
            fixture
                .server()
                .delete_message(&deleted.to_string())
                .await?
        );
        until(&mut newest, |state| !ids(state).contains(&deleted)).await?;
        let live = Timeline::live_at(session.clone(), channel(), deleted, config()).await;
        assert!(matches!(live, Err(TimelineError::AnchorDeleted)));
        let focused = Timeline::focused_at(session, channel(), deleted, config()).await;
        assert!(matches!(focused, Err(TimelineError::AnchorDeleted)));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

/// Deletes the anchor while the page older than it is held, after the anchor was located.
fn deleted_while_opening(username: &str, focused: bool) -> Result {
    let fixture = Fixture::new(40, vec![])?;
    fixture.run(async {
        let session = fixture.signed_in(username).await?;
        // The newest page (36 to 39) is cached. Opening at 36 refetches it, then fetches the
        // uncached page older than 36: both are held.
        let reader = Timeline::live(session.clone(), channel(), config()).await?;
        let mut newest_page = fixture
            .server()
            .hold_next_rest("GET", &message_path())
            .await?;
        let mut older_page = fixture
            .server()
            .hold_next_rest("GET", &message_path())
            .await?;
        let anchor = id(&fixture.messages[36])?;
        let opening = tokio::spawn({
            let session = session.clone();
            async move {
                if focused {
                    Timeline::focused_at(session, channel(), anchor, config()).await
                } else {
                    Timeline::live_at(session, channel(), anchor, config()).await
                }
            }
        });
        newest_page.wait_started().await?;
        newest_page.release();
        older_page.wait_started().await?;
        assert!(fixture.server().delete_message(&anchor.to_string()).await?);
        let mut seen = reader.subscribe()?;
        until(&mut seen, |state| !ids(state).contains(&anchor)).await?;
        older_page.release();
        assert!(matches!(opening.await?, Err(TimelineError::AnchorDeleted)));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn an_anchor_deleted_while_its_live_window_opens_is_reported_deleted() -> Result {
    deleted_while_opening("live-at-race", false)
}

#[test]
fn an_anchor_deleted_while_its_focused_window_opens_is_reported_deleted() -> Result {
    deleted_while_opening("focused-at-race", true)
}

#[test]
fn focused_at_opens_offline_at_the_edge_of_a_cached_run() -> Result {
    let fixture = Fixture::new(40, vec![])?;
    fixture.run(async {
        let session = fixture.signed_in("live-at-offline").await?;
        // Two cached runs: around message 5, and the newest page (36 to 39). The anchor opens
        // the newer run; nothing older than it is cached next to it.
        let around = fixture.messages[5]
            .cursor()
            .ok_or("fixture cursor missing")?;
        let _reply = Timeline::focused(session.clone(), channel(), around, config()).await?;
        let _reader = Timeline::live(session.clone(), channel(), config()).await?;
        fixture.server().set_gateway_accepting(false).await;
        let mut status = session.subscribe_connection();
        fixture.server().disconnect_gateways();
        while !matches!(
            status.borrow_and_update().state,
            papo_sdk::ConnectionState::Backoff { .. }
        ) {
            status.changed().await?;
        }

        let anchor = id(&fixture.messages[36])?;
        let timeline = Timeline::focused_at(session, channel(), anchor, config()).await?;
        assert_eq!(
            ids(&timeline.subscribe()?),
            id_range(&fixture.messages[36..])?
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn a_gap_between_the_anchor_and_the_newest_stays_a_gap() -> Result {
    let fixture = Fixture::new(40, vec![])?;
    fixture.run(async {
        let session = fixture.signed_in("live-at-gap").await?;
        // Two cached runs: around message 10 (read through a reply or a search) and the
        // newest page; nothing between them is known.
        let around = fixture.messages[10]
            .cursor()
            .ok_or("fixture cursor missing")?;
        let _reply = Timeline::focused(session.clone(), channel(), around, config()).await?;
        let anchor = id(&fixture.messages[10])?;
        let timeline = Timeline::live_at(session, channel(), anchor, config()).await?;
        let items = timeline.subscribe()?.items;
        let position = |wanted: Uuid| {
            items.iter().position(
                |item| matches!(item.as_ref(), TimelineItem::Message { id, .. } if *id == wanted),
            )
        };
        let at_anchor = position(anchor).ok_or("anchor missing")?;
        let at_newest = position(id(&fixture.messages[39])?).ok_or("newest missing")?;
        assert!(
            items
                .iter()
                .take(at_newest)
                .skip(at_anchor)
                .any(|item| matches!(item.as_ref(), TimelineItem::Gap(_))),
            "a cached anchor proves no continuity up to the newest"
        );
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn a_saved_reading_position_reopens_after_a_restart_and_is_left_unchanged() -> Result {
    let mut fixture = Fixture::new(40, vec![])?;
    let anchor = id(&fixture.messages[20])?;
    let saved = ReadingPosition {
        message_id: anchor,
        offset_units: -12,
    };
    let account = fixture.run(async {
        let session = fixture.signed_in("live-at-restart").await?;
        cache_everything(&session).await?;
        session
            .save_reading_position(channel(), Some(saved))
            .await?;
        Ok::<_, Box<dyn std::error::Error>>(session.account())
    })??;
    fixture.reopen()?;
    fixture.run(async {
        let session = fixture.client().handle().session(account)?;
        online(&session).await?;
        let mut positions = session.subscribe_reading_positions();
        while !positions
            .borrow_and_update()
            .channels
            .contains_key(&channel())
        {
            positions.changed().await?;
        }
        let restored = session.reading_position(channel()).ok_or("position lost")?;
        assert_eq!(restored, saved);
        let timeline =
            Timeline::live_at(session.clone(), channel(), restored.message_id, config()).await?;
        assert!(ids(&timeline.subscribe()?).contains(&anchor));
        // Opening, like fetching, never touches the saved position.
        assert_eq!(session.reading_position(channel()), Some(saved));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn live_open_after_restart_serves_authorized_cache_immediately_then_revalidates() -> Result {
    let mut fixture = Fixture::new(40, vec![])?;
    let arrival = Uuid::parse_str("90000000-0000-4000-8000-000000000099")?;
    let account = fixture.run(async {
        let session = fixture.signed_in("cache-reopen").await?;
        let initial = Timeline::live(session.clone(), channel(), config()).await?;
        let sub = initial.subscribe()?;
        // Mark the initial page read so startup unread-channel refresh does not prefetch it.
        initial
            .report_visible(
                sub.version,
                sub.generation,
                &ids(&sub),
                papo_sdk::VisibilityContinuity::Continuous,
            )
            .await?;
        Ok::<_, Box<dyn std::error::Error>>(session.account())
    })??;
    fixture.reopen()?;
    fixture.run(async {
        let session = fixture.client().handle().session(account)?;
        online(&session).await?;
        fixture
            .server()
            .seed_messages(
                CHANNEL,
                vec![Message {
                    id: Some(arrival.to_string()),
                    channel_id: Some(CHANNEL.into()),
                    author_id: fixture.messages[0].author_id.clone(),
                    content: Some("arrived while away".into()),
                    created_at: Some("2026-01-01T00:00:09.123456Z".into()),
                    ..Message::default()
                }],
            )
            .await?;
        let mut hold = fixture
            .server()
            .hold_next_rest("GET", &message_path())
            .await?;
        let timeline = tokio::time::timeout(
            std::time::Duration::from_secs(2),
            Timeline::live(session, channel(), config()),
        )
        .await??;
        let mut subscription = timeline.subscribe()?;
        assert_eq!(
            ids(&subscription),
            id_range(&fixture.messages[36..])?,
            "authorized cached messages must appear before REST revalidation finishes"
        );
        hold.wait_started().await?;
        hold.release();
        until(&mut subscription, |state| ids(state).contains(&arrival)).await?;
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn partial_live_chunk_revalidates_and_expands_to_full_page() -> Result {
    let fixture = Fixture::new(40, vec![])?;
    let live_arrival = Uuid::parse_str("90000000-0000-4000-8000-000000000101")?;
    fixture.run(async {
        let session = fixture.signed_in("live-chunk").await?;
        // A live message arrives in an uncached channel, creating a 1-message newest chunk
        // with `oldest_complete = false` (`Model::page` marks it stale).
        let mut events = session.subscribe_events();
        fixture
            .server()
            .publish_message(Message {
                id: Some(live_arrival.to_string()),
                channel_id: Some(CHANNEL.into()),
                author_id: fixture.messages[0].author_id.clone(),
                content: Some("single live arrival".into()),
                created_at: Some("2026-01-01T00:00:09.123456Z".into()),
                ..Message::default()
            })
            .await?;
        while events.next().await?.value.kind() != "message" {}
        // Opening must NOT stop at the 1-message chunk: background revalidation fetches the full
        // 4-message newest page and reconciles the lower bound so older history joins.
        let timeline = Timeline::live(session, channel(), config()).await?;
        let mut subscription = timeline.subscribe()?;
        let mut expected = id_range(&fixture.messages[37..])?;
        expected.push(live_arrival);
        until(&mut subscription, |state| ids(state) == expected).await?;
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn revalidation_reconciles_bounds_when_newest_cached_messages_were_deleted_offline() -> Result {
    let mut fixture = Fixture::new(40, vec![])?;
    let account = fixture.run(async {
        let session = fixture.signed_in("del-reopen").await?;
        let initial = Timeline::live(session.clone(), channel(), config()).await?;
        let sub = initial.subscribe()?;
        assert_eq!(ids(&sub), id_range(&fixture.messages[36..])?);
        initial
            .report_visible(
                sub.version,
                sub.generation,
                &ids(&sub),
                papo_sdk::VisibilityContinuity::Continuous,
            )
            .await?;
        Ok::<_, Box<dyn std::error::Error>>(session.account())
    })??;
    // Close the client completely, then delete all four cached newest messages (36..40) on the
    // server while offline so no live WebSocket deletion events can reach the client.
    fixture.close_client()?;
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()?
        .block_on(async {
            for message in &fixture.messages[36..] {
                let msg_id = message.id.as_deref().ok_or("id")?;
                assert!(fixture.server().delete_message(msg_id).await?);
            }
            Ok::<_, Box<dyn std::error::Error>>(())
        })?;
    fixture.reopen()?;
    fixture.run(async {
        let session = fixture.client().handle().session(account)?;
        online(&session).await?;
        let mut hold = fixture
            .server()
            .hold_next_rest("GET", &message_path())
            .await?;
        let timeline = Timeline::live(session, channel(), config()).await?;
        let mut subscription = timeline.subscribe()?;
        // Initial cached display shows [36..40] with lower bound = message 36.
        assert_eq!(ids(&subscription), id_range(&fixture.messages[36..])?);
        hold.wait_started().await?;
        hold.release();
        // Authoritative revalidation returns [32..36], all strictly older than old lower bound 36:
        // the timeline must lower its bound and display [32..36].
        let expected = id_range(&fixture.messages[32..36])?;
        until(&mut subscription, |state| ids(state) == expected).await?;
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn concurrent_windows_deduplicate_revalidation_and_transient_error_retries() -> Result {
    let mut fixture = Fixture::new(40, vec![])?;
    let arrival = Uuid::parse_str("90000000-0000-4000-8000-000000000102")?;
    let account = fixture.run(async {
        let session = fixture.signed_in("dedup-retry").await?;
        let initial = Timeline::live(session.clone(), channel(), config()).await?;
        let sub = initial.subscribe()?;
        initial
            .report_visible(
                sub.version,
                sub.generation,
                &ids(&sub),
                papo_sdk::VisibilityContinuity::Continuous,
            )
            .await?;
        Ok::<_, Box<dyn std::error::Error>>(session.account())
    })??;
    fixture.reopen()?;
    fixture.run(async {
        let session = fixture.client().handle().session(account)?;
        online(&session).await?;
        fixture
            .server()
            .seed_messages(
                CHANNEL,
                vec![Message {
                    id: Some(arrival.to_string()),
                    channel_id: Some(CHANNEL.into()),
                    author_id: fixture.messages[0].author_id.clone(),
                    content: Some("after transient failure".into()),
                    created_at: Some("2026-01-01T00:00:09.123456Z".into()),
                    ..Message::default()
                }],
            )
            .await?;
        // Inject one transient 500 on the first revalidation attempt: bounded retry must recover.
        fixture
            .server()
            .fail_next_rest("GET", &message_path(), 500)
            .await?;
        let first = Timeline::live(session.clone(), channel(), config()).await?;
        let second = Timeline::live(session.clone(), channel(), config()).await?;
        let mut sub_second = second.subscribe()?;
        // Drop the first window mid-revalidation; the second window must still converge cleanly.
        drop(first);
        until(&mut sub_second, |state| ids(state).contains(&arrival)).await?;
        // Reopening again stays coherent with no corrupted persistence state.
        let third = Timeline::live(session, channel(), config()).await?;
        assert!(ids(&third.subscribe()?).contains(&arrival));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}
