//! Authorized partial neighborhoods over held loopback responses. A cached cursor must
//! position its window without crossing a gap or waiting for either missing side.

use super::support::{Fixture, Result, channel, config, ids, until};
use papo_sdk::{HistoryOrder, Message, Uuid};
use papo_sdk_ui::{Timeline, TimelineItem};

#[derive(Clone, Copy)]
enum Anchor {
    Live,
    Focused,
    Exact,
}

fn message_id(message: &Message) -> Result<Uuid> {
    Ok(Uuid::parse_str(message.id.as_deref().ok_or("missing id")?)?)
}

fn partial_open(kind: Anchor) -> Result {
    let fixture = Fixture::new(40, vec![])?;
    fixture.run(async {
        let session = fixture.signed_in("partial-anchor").await?;
        // An unrelated older chunk must not become the focus when the predecessor is missing.
        let detached = fixture.messages[10].cursor().ok_or("missing cursor")?;
        let _distant = Timeline::focused(session.clone(), channel(), detached, config()).await?;
        let _live = Timeline::live(session.clone(), channel(), config()).await?;
        let anchor = message_id(&fixture.messages[36])?;
        let focus = fixture.messages[36].cursor().ok_or("missing cursor")?;
        let make_ids = |start: usize| {
            fixture.messages[start..].iter().map(message_id).collect::<Result<Vec<_>>>()
        };
        let path = format!("/channels/{}/messages", channel());
        let mut hold = fixture.server().hold_next_rest("GET", &path).await?;
        // A live window can revalidate the newest and the older side in either order.
        let other = fixture.server().hold_next_rest("GET", &path).await?;
        let timeline = match kind {
            Anchor::Live => Timeline::live_at(session, channel(), anchor, config()).await?,
            Anchor::Focused => Timeline::focused_at(session, channel(), anchor, config()).await?,
            Anchor::Exact => Timeline::focused(session, channel(), focus.clone(), config()).await?,
        };
        let mut view = timeline.subscribe()?;
        assert_eq!(ids(&view), make_ids(36)?);
        assert!(view.items.iter().any(|item| {
            matches!(item.as_ref(), TimelineItem::Gap(gap) if gap.order == HistoryOrder::Desc && gap.cursor == focus)
        }));
        hold.wait_started().await?;
        other.release();
        hold.release();
        let expected = make_ids(32)?;
        until(&mut view, |view| ids(view) == expected).await?;
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn live_at_shows_a_held_anchor_and_gap_before_the_missing_page() -> Result {
    partial_open(Anchor::Live)
}

#[test]
fn focused_at_shows_a_held_anchor_and_gap_before_the_missing_page() -> Result {
    partial_open(Anchor::Focused)
}

#[test]
fn exact_focus_at_a_gap_stays_on_the_target_before_and_after_rest() -> Result {
    partial_open(Anchor::Exact)
}

#[test]
fn deleting_a_warm_anchor_during_revalidation_does_not_resurrect_it() -> Result {
    let fixture = Fixture::new(40, vec![])?;
    fixture.run(async {
        let session = fixture.signed_in("partial-deleted").await?;
        let _reader = Timeline::live(session.clone(), channel(), config()).await?;
        let anchor = message_id(&fixture.messages[36])?;
        let mut hold = fixture
            .server()
            .hold_next_rest("GET", &format!("/channels/{}/messages", channel()))
            .await?;
        let timeline = Timeline::focused_at(session, channel(), anchor, config()).await?;
        let mut view = timeline.subscribe()?;
        assert!(ids(&view).contains(&anchor));
        hold.wait_started().await?;
        assert!(fixture.server().delete_message(&anchor.to_string()).await?);
        until(&mut view, |view| !ids(view).contains(&anchor)).await?;
        hold.release();
        let oldest = message_id(&fixture.messages[32])?;
        until(&mut view, |view| ids(view).contains(&oldest)).await?;
        assert!(!ids(&view).contains(&anchor));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

#[test]
fn live_reach_near_the_limit_is_checked_after_fetching_the_missing_newest_edge() -> Result {
    let fixture = Fixture::new(120, vec![])?;
    fixture.run(async {
        let session = fixture.signed_in("partial-limit").await?;
        let start = fixture.messages[0].cursor().ok_or("missing cursor")?;
        let history = session.history(channel()).await?;
        // The anchor has 79 newer held messages. A disjoint newest page puts it over 80.
        let page = history
            .page(papo_sdk::HistoryQuery {
                cursor: Some(&start),
                order: HistoryOrder::Asc,
                limit: Some(80),
            })
            .await?;
        assert_eq!(page.messages.len(), 80);
        let anchor = message_id(&fixture.messages[1])?;
        let mut hold = fixture
            .server()
            .hold_next_rest("GET", &format!("/channels/{}/messages", channel()))
            .await?;
        let opening = Timeline::live_at(session, channel(), anchor, config());
        tokio::pin!(opening);
        tokio::select! {
            _ = &mut opening => panic!("the reach is not known until the newest page arrives"),
            started = hold.wait_started() => started?,
        }
        hold.release();
        assert!(matches!(
            opening.await,
            Err(papo_sdk_ui::TimelineError::AnchorTooFar)
        ));
        Ok::<_, Box<dyn std::error::Error>>(())
    })??;
    fixture.finish()
}

/// Polls `future` to completion on this thread, which has no Tokio runtime.
fn block_on_non_tokio<F: std::future::Future>(future: F) -> F::Output {
    use std::{
        pin::pin,
        sync::Arc,
        task::{Context, Poll, Wake, Waker},
    };

    struct ThreadWaker(std::thread::Thread);
    impl Wake for ThreadWaker {
        fn wake(self: Arc<Self>) {
            self.0.unpark();
        }
    }

    assert!(tokio::runtime::Handle::try_current().is_err());
    let waker = Waker::from(Arc::new(ThreadWaker(std::thread::current())));
    let mut cx = Context::from_waker(&waker);
    let mut future = pin!(future);
    loop {
        match future.as_mut().poll(&mut cx) {
            Poll::Ready(output) => return output,
            Poll::Pending => std::thread::park(),
        }
    }
}

#[test]
fn warm_open_reconciles_from_a_foreign_executor() -> Result {
    let fixture = Fixture::new(40, vec![])?;
    let session = fixture.run(fixture.signed_in("foreign-open"))??;
    let _live = fixture.run(Timeline::live(session.clone(), channel(), config()))??;
    let anchor = message_id(&fixture.messages[36])?;
    let mut hold = fixture.run(
        fixture
            .server()
            .hold_next_rest("GET", &format!("/channels/{}/messages", channel())),
    )??;
    let timeline = block_on_non_tokio(Timeline::focused_at(session, channel(), anchor, config()))?;
    let mut view = timeline.subscribe()?;
    let older = message_id(&fixture.messages[32])?;
    assert!(!ids(&view).contains(&older));
    fixture.run(hold.wait_started())??;
    hold.release();
    fixture.run(until(&mut view, |view| ids(view).contains(&older)))??;
    fixture.finish()
}
