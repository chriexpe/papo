//! What a window loads to set its first bounds, and the canonical subscription it starts from:
//! the newest page, an exact cursor's neighborhood, or, for a message known only by its ID (a
//! saved reading position), the newest page plus a reach back to it or its own neighborhood.
//! Locating an ID is the history owner's (`HistorySnapshot::locate`); bounds, projection and
//! publication stay in `state`.

use std::sync::Arc;

use papo_sdk::{
    HistoryCursor, HistoryHandle, HistoryOrder, HistoryQuery, HistoryRevalidation, HistorySnapshot,
    HistorySubscription, LocatedMessage, Message, MessageKey, Uuid,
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

/// Whether the newest edge of `snapshot` was already proven in `snapshot.generation`.
fn newest_fresh(snapshot: &HistorySnapshot) -> bool {
    snapshot.server_live_complete
        || snapshot.chunks.last().is_some_and(|chunk| {
            chunk.newest_complete && chunk.generation == Some(snapshot.generation)
        })
}

/// The inclusive `(first, last)` keys of `chunk`.
fn chunk_bounds(chunk: &papo_sdk::HistoryChunk) -> Option<(MessageKey, MessageKey)> {
    let first = MessageKey::from_cursor(&chunk.first).ok()?;
    let last = MessageKey::from_cursor(&chunk.last).ok()?;
    Some((first, last))
}

/// The chunk covering `key`, if any.
fn chunk_of<'a>(
    snapshot: &'a HistorySnapshot,
    key: MessageKey,
) -> Option<&'a papo_sdk::HistoryChunk> {
    snapshot
        .chunks
        .iter()
        .find(|chunk| chunk_bounds(chunk).is_some_and(|(first, last)| key >= first && key <= last))
}

/// Messages in `snapshot` strictly within `[lower, upper]` (inclusive), never crossing a gap.
fn messages_in_bounds(
    snapshot: &HistorySnapshot,
    lower: MessageKey,
    upper: MessageKey,
) -> Vec<Arc<Message>> {
    snapshot
        .messages
        .iter()
        .filter(|message| {
            message
                .cursor()
                .and_then(|cursor| MessageKey::from_cursor(&cursor).ok())
                .is_some_and(|key| key >= lower && key <= upper)
        })
        .cloned()
        .collect()
}

/// Loads what `opening` needs. A focused cursor must already be a valid key.
///
/// When authorized cached history already satisfies the initial viewport (e.g. reopening a
/// channel after restart or reconnect), returns cached rows immediately and triggers cancellable
/// background revalidation through the canonical `HistoryHandle` instead of blocking on REST RTT.
pub(super) async fn load(
    history: &HistoryHandle,
    opening: &Opening,
    page_size: u8,
) -> Result<Loaded, TimelineError> {
    let limit = usize::from(page_size);
    match opening {
        Opening::Live => {
            let subscription = history.subscribe().await?;
            if let Some(newest_chunk) = subscription
                .snapshot
                .chunks
                .last()
                .filter(|chunk| chunk.newest_complete)
                && let Some((chunk_first, chunk_last)) = chunk_bounds(newest_chunk)
            {
                let in_chunk = messages_in_bounds(&subscription.snapshot, chunk_first, chunk_last);
                if !in_chunk.is_empty() {
                    let messages: Vec<Arc<Message>> =
                        in_chunk.into_iter().rev().take(limit).collect();
                    let mut revalidations = Vec::new();
                    if !newest_fresh(&subscription.snapshot)
                        && let Some(guard) = history.revalidate(HistoryQuery {
                            cursor: None,
                            order: HistoryOrder::Desc,
                            limit: Some(page_size),
                        })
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
            let messages = newest(history, page_size).await?;
            let subscription = history.subscribe().await?;
            Ok(Loaded {
                messages,
                subscription,
                revalidations: Vec::new(),
            })
        }
        Opening::Focused(cursor) => {
            let messages = neighborhood(history, cursor, page_size).await?;
            let subscription = history.subscribe().await?;
            Ok(Loaded {
                messages,
                subscription,
                revalidations: Vec::new(),
            })
        }
        Opening::LiveAt(anchor) => {
            let subscription = history.subscribe().await?;
            if let Some(newest_chunk) = subscription
                .snapshot
                .chunks
                .last()
                .filter(|chunk| chunk.newest_complete)
                && let Some((newest_first, newest_last)) = chunk_bounds(newest_chunk)
                && let Ok((message, newer)) = held(&subscription.snapshot, *anchor)
            {
                if newer >= MAX_REACH_BACK_PAGES * limit {
                    return Err(TimelineError::AnchorTooFar);
                }
                let cursor = message.cursor().ok_or(TimelineError::InvalidCursor)?;
                let anchor_key = MessageKey::from_cursor(&cursor)?;
                if let Some(anchor_chunk) = chunk_of(&subscription.snapshot, anchor_key)
                    && let Some((anchor_first, _)) = chunk_bounds(anchor_chunk)
                {
                    // Stay strictly within `anchor_chunk` so we never bridge an unknown gap.
                    let older_in_chunk: Vec<Arc<Message>> = subscription
                        .snapshot
                        .messages
                        .iter()
                        .filter(|m| {
                            m.cursor()
                                .and_then(|c| MessageKey::from_cursor(&c).ok())
                                .is_some_and(|k| k >= anchor_first && k < anchor_key)
                        })
                        .cloned()
                        .collect();
                    let older_covered =
                        older_in_chunk.len() >= limit || anchor_chunk.oldest_complete;
                    let newest_in_chunk =
                        messages_in_bounds(&subscription.snapshot, newest_first, newest_last);
                    if older_covered && !newest_in_chunk.is_empty() {
                        let mut messages: Vec<Arc<Message>> =
                            newest_in_chunk.into_iter().rev().take(limit).collect();
                        messages.extend(older_in_chunk.into_iter().rev().take(limit));
                        messages.push(message);
                        let mut revalidations = Vec::new();
                        if !newest_fresh(&subscription.snapshot)
                            && let Some(guard) = history.revalidate(HistoryQuery {
                                cursor: None,
                                order: HistoryOrder::Desc,
                                limit: Some(page_size),
                            })
                        {
                            revalidations.push(guard);
                        }
                        if anchor_chunk.generation != Some(subscription.snapshot.generation)
                            && let Some(guard) = history.revalidate(HistoryQuery {
                                cursor: Some(&cursor),
                                order: HistoryOrder::Desc,
                                limit: Some(page_size),
                            })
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
            }
            // Fall back to synchronous load when the anchor or its older context isn't cached.
            let newest = newest(history, page_size).await?;
            let subscription = history.subscribe().await?;
            let (message, newer) = held(&subscription.snapshot, *anchor)?;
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
        Opening::FocusedAt(anchor) => {
            let subscription = history.subscribe().await?;
            if let Ok((message, _)) = held(&subscription.snapshot, *anchor) {
                let cursor = message.cursor().ok_or(TimelineError::InvalidCursor)?;
                let anchor_key = MessageKey::from_cursor(&cursor)?;
                if let Some(anchor_chunk) = chunk_of(&subscription.snapshot, anchor_key)
                    && let Some((anchor_first, anchor_last)) = chunk_bounds(anchor_chunk)
                {
                    let older_in_chunk: Vec<Arc<Message>> = subscription
                        .snapshot
                        .messages
                        .iter()
                        .filter(|m| {
                            m.cursor()
                                .and_then(|c| MessageKey::from_cursor(&c).ok())
                                .is_some_and(|k| k >= anchor_first && k < anchor_key)
                        })
                        .cloned()
                        .collect();
                    let newer_in_chunk: Vec<Arc<Message>> = subscription
                        .snapshot
                        .messages
                        .iter()
                        .filter(|m| {
                            m.cursor()
                                .and_then(|c| MessageKey::from_cursor(&c).ok())
                                .is_some_and(|k| k > anchor_key && k <= anchor_last)
                        })
                        .cloned()
                        .collect();
                    let older_covered =
                        older_in_chunk.len() >= limit || anchor_chunk.oldest_complete;
                    let newer_covered =
                        newer_in_chunk.len() >= limit || anchor_chunk.newest_complete;
                    if older_covered && newer_covered {
                        let mut messages: Vec<Arc<Message>> =
                            newer_in_chunk.into_iter().take(limit).collect();
                        messages.extend(older_in_chunk.into_iter().rev().take(limit));
                        messages.push(message);
                        let mut revalidations = Vec::new();
                        if anchor_chunk.generation != Some(subscription.snapshot.generation) {
                            if let Some(guard) = history.revalidate(HistoryQuery {
                                cursor: Some(&cursor),
                                order: HistoryOrder::Asc,
                                limit: Some(page_size),
                            }) {
                                revalidations.push(guard);
                            }
                            if let Some(guard) = history.revalidate(HistoryQuery {
                                cursor: Some(&cursor),
                                order: HistoryOrder::Desc,
                                limit: Some(page_size),
                            }) {
                                revalidations.push(guard);
                            }
                        }
                        return Ok(Loaded {
                            messages,
                            subscription,
                            revalidations,
                        });
                    }
                }
            }
            // Fall back to synchronous load when the anchor or its neighborhood isn't cached.
            let _ = newest(history, page_size).await?;
            let subscription = history.subscribe().await?;
            let (message, _) = held(&subscription.snapshot, *anchor)?;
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
    }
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
