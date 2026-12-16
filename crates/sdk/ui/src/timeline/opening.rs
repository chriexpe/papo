//! What a window loads to set its first bounds, and the canonical subscription it starts from:
//! the newest page, an exact cursor's neighborhood, or, for a message known only by its ID (a
//! saved reading position), the newest page plus a reach back to it or its own neighborhood.
//! Locating an ID is the history owner's (`HistorySnapshot::locate`); bounds, projection and
//! publication stay in `state`.

use std::sync::Arc;

use papo_sdk::{
    HistoryCursor, HistoryHandle, HistoryOrder, HistoryQuery, HistoryRevalidation, HistorySnapshot,
    HistorySubscription, LocatedMessage, Message, Uuid,
};

use super::TimelineError;

/// How far back a live window may reach to an anchor, in pages counted from the newest cached
/// message. Every message between the anchor and the newest joins a live window, which is
/// projected (and parsed) whole on open and on each later change; a farther anchor opens in a
/// bounded focused neighborhood instead.
pub(super) const MAX_REACH_BACK_PAGES: usize = 20;

/// How a window opens.
pub(super) enum Opening {
    /// The newest page; the window follows new messages.
    Live,
    /// The newest page, then a cached anchor and one page older than it; followed live.
    LiveAt(Uuid),
    /// An exact cursor's neighborhood; the window never follows new messages.
    Focused(HistoryCursor),
    /// A cached anchor's neighborhood, at any distance; never follows new messages.
    FocusedAt(Uuid),
}

impl Opening {
    /// Whether the window's newest bound follows future messages.
    pub(super) fn is_live(&self) -> bool {
        matches!(self, Self::Live | Self::LiveAt(_))
    }

    /// The message an opening by ID is anchored on.
    pub(super) fn anchor(&self) -> Option<Uuid> {
        match self {
            Self::LiveAt(anchor) | Self::FocusedAt(anchor) => Some(*anchor),
            Self::Live | Self::Focused(_) => None,
        }
    }
}

/// The messages that bound a new window, the canonical subscription it starts from, and any
/// asynchronous background revalidation guards keeping persisted cache-first opens fresh.
pub(super) struct Loaded {
    pub messages: Vec<Arc<Message>>,
    pub subscription: HistorySubscription,
    pub revalidations: Vec<HistoryRevalidation>,
}

/// Whether `snapshot` already holds a newest-edge chunk (rather than only a detached historical
/// focused chunk), so showing its newest page first is safe for a live window.
fn has_newest_edge(snapshot: &HistorySnapshot) -> bool {
    snapshot
        .chunks
        .last()
        .is_some_and(|chunk| chunk.newest_complete)
}

/// Loads what `opening` needs. A focused cursor must already be a valid key.
///
/// Consumes canonical `HistoryHandle::cached_page` (`O(log N + limit)` ordered lookup + single
/// SDK freshness/coverage policy). When authorized cached history already satisfies the initial
/// viewport, returns cached rows immediately and triggers cancellable background revalidation
/// whenever `HistoryPage::stale` is `true` — including partial newest chunks or prior-generation
/// persisted rows.
pub(super) async fn load(
    history: &HistoryHandle,
    opening: &Opening,
    page_size: u8,
) -> Result<Loaded, TimelineError> {
    match opening {
        Opening::Live => load_live(history, page_size).await,
        Opening::Focused(cursor) => {
            let messages = neighborhood(history, cursor, page_size).await?;
            let subscription = history.subscribe().await?;
            Ok(Loaded {
                messages,
                subscription,
                revalidations: Vec::new(),
            })
        }
        Opening::LiveAt(anchor) => load_live_at(history, *anchor, page_size).await,
        Opening::FocusedAt(anchor) => load_focused_at(history, *anchor, page_size).await,
    }
}

async fn load_live(history: &HistoryHandle, page_size: u8) -> Result<Loaded, TimelineError> {
    let query = HistoryQuery {
        cursor: None,
        order: HistoryOrder::Desc,
        limit: Some(page_size),
    };
    let cached = history.cached_page(&query).await?;
    let subscription = history.subscribe().await?;
    if !cached.messages.is_empty() && has_newest_edge(&subscription.snapshot) {
        let mut revalidations = Vec::new();
        if cached.stale
            && let Some(guard) = history.revalidate(&query)
        {
            revalidations.push(guard);
        }
        return Ok(Loaded {
            messages: cached.messages,
            subscription,
            revalidations,
        });
    }
    let messages = newest(history, page_size).await?;
    let subscription = history.subscribe().await?;
    Ok(Loaded {
        messages,
        subscription,
        revalidations: Vec::new(),
    })
}

async fn load_live_at(
    history: &HistoryHandle,
    anchor: Uuid,
    page_size: u8,
) -> Result<Loaded, TimelineError> {
    let limit = usize::from(page_size);
    let newest_query = HistoryQuery {
        cursor: None,
        order: HistoryOrder::Desc,
        limit: Some(page_size),
    };
    let cached_newest = history.cached_page(&newest_query).await?;
    let subscription = history.subscribe().await?;
    if !cached_newest.messages.is_empty()
        && has_newest_edge(&subscription.snapshot)
        && let Ok((message, newer)) = held(&subscription.snapshot, anchor)
    {
        if newer >= MAX_REACH_BACK_PAGES * limit {
            return Err(TimelineError::AnchorTooFar);
        }
        let cursor = message.cursor().ok_or(TimelineError::InvalidCursor)?;
        let older_query = HistoryQuery {
            cursor: Some(&cursor),
            order: HistoryOrder::Desc,
            limit: Some(page_size),
        };
        let cached_older = history.cached_page(&older_query).await?;
        if cached_older.messages.len() >= limit || !cached_older.has_more {
            let mut messages = cached_newest.messages;
            messages.extend(cached_older.messages);
            messages.push(message);
            let mut revalidations = Vec::new();
            if cached_newest.stale
                && let Some(guard) = history.revalidate(&newest_query)
            {
                revalidations.push(guard);
            }
            if cached_older.stale
                && let Some(guard) = history.revalidate(&older_query)
            {
                revalidations.push(guard);
            }
            return Ok(Loaded {
                messages,
                subscription,
                revalidations,
            });
        }
    }
    // Fall back to synchronous load when the anchor or its older context isn't cached.
    let newest = newest(history, page_size).await?;
    let subscription = history.subscribe().await?;
    let (message, newer) = held(&subscription.snapshot, anchor)?;
    let cursor = message.cursor().ok_or(TimelineError::InvalidCursor)?;
    if newer >= MAX_REACH_BACK_PAGES * limit {
        return Err(TimelineError::AnchorTooFar);
    }
    let mut messages = newest;
    messages.extend(older(history, &cursor, page_size).await?);
    messages.push(message);
    Ok(Loaded {
        messages,
        subscription,
        revalidations: Vec::new(),
    })
}

async fn load_focused_at(
    history: &HistoryHandle,
    anchor: Uuid,
    page_size: u8,
) -> Result<Loaded, TimelineError> {
    let limit = usize::from(page_size);
    let subscription = history.subscribe().await?;
    if let Ok((message, _)) = held(&subscription.snapshot, anchor) {
        let cursor = message.cursor().ok_or(TimelineError::InvalidCursor)?;
        let newer_query = HistoryQuery {
            cursor: Some(&cursor),
            order: HistoryOrder::Asc,
            limit: Some(page_size),
        };
        let older_query = HistoryQuery {
            cursor: Some(&cursor),
            order: HistoryOrder::Desc,
            limit: Some(page_size),
        };
        let cached_newer = history.cached_page(&newer_query).await?;
        let cached_older = history.cached_page(&older_query).await?;
        let older_covered = cached_older.messages.len() >= limit || !cached_older.has_more;
        let newer_covered = cached_newer.messages.len() >= limit || !cached_newer.has_more;
        if older_covered && newer_covered {
            let mut messages = cached_newer.messages;
            messages.extend(cached_older.messages);
            messages.push(message);
            let mut revalidations = Vec::new();
            if cached_newer.stale
                && let Some(guard) = history.revalidate(&newer_query)
            {
                revalidations.push(guard);
            }
            if cached_older.stale
                && let Some(guard) = history.revalidate(&older_query)
            {
                revalidations.push(guard);
            }
            return Ok(Loaded {
                messages,
                subscription,
                revalidations,
            });
        }
    }
    // Fall back to synchronous load when the anchor or its neighborhood isn't cached.
    let _ = newest(history, page_size).await?;
    let subscription = history.subscribe().await?;
    let (message, _) = held(&subscription.snapshot, anchor)?;
    let cursor = message.cursor().ok_or(TimelineError::InvalidCursor)?;
    let mut messages = page(history, Some(&cursor), HistoryOrder::Asc, page_size).await?;
    messages.extend(older(history, &cursor, page_size).await?);
    messages.push(message);
    Ok(Loaded {
        messages,
        subscription,
        revalidations: Vec::new(),
    })
}

async fn newest(
    history: &HistoryHandle,
    page_size: u8,
) -> Result<Vec<Arc<Message>>, TimelineError> {
    page(history, None, HistoryOrder::Desc, page_size).await
}

/// Up to one page strictly older than `cursor`.
async fn older(
    history: &HistoryHandle,
    cursor: &HistoryCursor,
    page_size: u8,
) -> Result<Vec<Arc<Message>>, TimelineError> {
    page(history, Some(cursor), HistoryOrder::Desc, page_size).await
}

async fn page(
    history: &HistoryHandle,
    cursor: Option<&HistoryCursor>,
    order: HistoryOrder,
    page_size: u8,
) -> Result<Vec<Arc<Message>>, TimelineError> {
    Ok(history
        .page(HistoryQuery {
            cursor,
            order,
            limit: Some(page_size),
        })
        .await?
        .messages)
}

/// An exact cursor's neighborhood: a page older than it, then a page forward from there.
/// `FocusMissing` when the server's neighborhood lacks the target.
async fn neighborhood(
    history: &HistoryHandle,
    focus: &HistoryCursor,
    page_size: u8,
) -> Result<Vec<Arc<Message>>, TimelineError> {
    let mut messages = older(history, focus, page_size).await?;
    // The pin has no GET-by-ID route. Fetching forward from its nearest older row includes
    // the target using only exact server-supplied cursors, including equal-time UUID ties.
    let before = messages.first().and_then(|message| message.cursor());
    messages.extend(page(history, before.as_ref(), HistoryOrder::Asc, page_size).await?);
    if !messages
        .iter()
        .any(|message| message.cursor().as_ref() == Some(focus))
    {
        return Err(TimelineError::FocusMissing);
    }
    Ok(messages)
}

/// The held anchor and how many cached messages are newer than it.
fn held(snapshot: &HistorySnapshot, anchor: Uuid) -> Result<(Arc<Message>, usize), TimelineError> {
    match snapshot.locate(anchor)? {
        LocatedMessage::Held { index, .. } => Ok((
            Arc::clone(&snapshot.messages[index]),
            snapshot.messages.len() - 1 - index,
        )),
        LocatedMessage::Deleted => Err(TimelineError::AnchorDeleted),
        LocatedMessage::Unknown => Err(TimelineError::FocusMissing),
    }
}
