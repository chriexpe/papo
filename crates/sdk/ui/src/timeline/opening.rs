//! What a window loads to set its first bounds, and the canonical subscription it starts from:
//! the newest page, an exact cursor's neighborhood, or, for a message known only by its ID (a
//! saved reading position), the newest page plus a reach back to it or its own neighborhood.
//! Locating an ID is the history owner's (`HistorySnapshot::locate`); bounds, projection and
//! publication stay in `state`.

use std::sync::{Arc, Weak};

use papo_sdk::{
    Generation, HistoryCursor, HistoryHandle, HistoryOrder, HistoryPage, HistoryQuery,
    HistoryRevalidation, HistorySnapshot, HistorySource, HistorySubscription, LocatedMessage,
    MessageKey, Uuid,
};

use super::{Owner, TimelineError};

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

    /// A deletion or eviction may have raced the last page, even for a cached opening.
    pub(super) fn check_anchor(&self, snapshot: &HistorySnapshot) -> Result<(), TimelineError> {
        match self {
            Self::Live => Ok(()),
            Self::LiveAt(id) | Self::FocusedAt(id) => held(snapshot, *id).map(|_| ()),
            Self::Focused(focus) => {
                if holds_exact(snapshot, focus)? {
                    Ok(())
                } else {
                    Err(TimelineError::FocusMissing)
                }
            }
        }
    }
}

/// The canonical subscription holds the payloads. Only page boundaries belong to a window.
pub(super) struct Loaded {
    pub cursors: Vec<HistoryCursor>,
    pub subscription: HistorySubscription,
    pub revalidations: Vec<Revalidation>,
}

pub(super) struct Revalidation {
    request: HistoryRevalidation,
    /// An exact focus at an older gap must find its predecessor before fetching forward.
    then_forward: bool,
}

impl Loaded {
    fn new(subscription: HistorySubscription) -> Self {
        Self {
            cursors: Vec::new(),
            subscription,
            revalidations: Vec::new(),
        }
    }

    fn include(&mut self, page: &HistoryPage) -> Result<(), TimelineError> {
        if page.generation != self.subscription.snapshot.generation {
            return Err(TimelineError::StaleSnapshot);
        }
        self.cursors.extend(page_cursors(page)?);
        Ok(())
    }

    fn cached(
        &mut self,
        history: &HistoryHandle,
        query: &HistoryQuery<'_>,
        page: &HistoryPage,
        then_forward: bool,
    ) -> Result<(), TimelineError> {
        self.include(page)?;
        if page.stale {
            self.revalidate(history, query, then_forward);
        }
        Ok(())
    }

    fn revalidate(
        &mut self,
        history: &HistoryHandle,
        query: &HistoryQuery<'_>,
        then_forward: bool,
    ) {
        if let Some(request) = history.revalidate(query) {
            self.revalidations.push(Revalidation {
                request,
                then_forward,
            });
        }
    }
}

/// Pages are ordered. A terminal cursor may survive deletion of its message. Only a cache
/// page's gap describes the end of its own run (the server can report a gap beyond it).
pub(super) fn page_cursors(
    page: &HistoryPage,
) -> Result<impl Iterator<Item = HistoryCursor>, TimelineError> {
    let first = page
        .messages
        .first()
        .map(|message| message.cursor().ok_or(TimelineError::InvalidCursor))
        .transpose()?;
    let gap = if page.source == HistorySource::Cache {
        page.gap.as_ref().map(|gap| gap.cursor.clone())
    } else {
        None
    };
    Ok(first.into_iter().chain(page.next_cursor.clone()).chain(gap))
}

fn query(cursor: Option<&HistoryCursor>, order: HistoryOrder, page_size: u8) -> HistoryQuery<'_> {
    HistoryQuery {
        cursor,
        order,
        limit: Some(page_size),
    }
}

/// A held anchor and the canonical page gaps are enough to position a partial neighborhood.
/// Without an anchor a live window still needs a newest edge. An anchored window may
/// show a gap there only when the incoming page cannot push it past the live reach.
pub(super) async fn load(
    history: &HistoryHandle,
    opening: &Opening,
    page_size: u8,
) -> Result<Loaded, TimelineError> {
    let mut loaded = Loaded::new(history.subscribe().await?);
    if let Opening::Focused(focus) = opening {
        return exact(history, loaded, focus, page_size).await;
    }
    let anchor = match opening {
        Opening::LiveAt(id) | Opening::FocusedAt(id) => Some(*id),
        Opening::Live | Opening::Focused(_) => None,
    };
    let snapshot = &loaded.subscription.snapshot;
    let held_anchor = anchor.map(|id| held(snapshot, id)).transpose();
    let newest = query(None, HistoryOrder::Desc, page_size);
    let has_newest_edge = snapshot
        .chunks
        .last()
        .is_some_and(|chunk| chunk.newest_complete);
    let cached_newest = if opening.is_live() && has_newest_edge && held_anchor.is_ok() {
        Some(history.cached_page(&newest).await?).filter(|page| !page.messages.is_empty())
    } else {
        None
    };
    let reach = MAX_REACH_BACK_PAGES * usize::from(page_size);
    let room_for_newest = matches!(&held_anchor, Ok(Some((_, newer)))
        if newer.saturating_add(usize::from(page_size)) < reach);
    let cached =
        held_anchor.is_ok() && (!opening.is_live() || cached_newest.is_some() || room_for_newest);
    let anchor = if cached {
        if let Some(page) = cached_newest {
            loaded.cached(history, &newest, &page, false)?;
        } else if opening.is_live() {
            loaded.revalidate(history, &newest, false);
        }
        held_anchor?
    } else {
        // An uncached ID has no GET-by-ID route. A newest page can still locate it.
        let page = history.page(newest).await?;
        loaded = Loaded::new(history.subscribe().await?);
        if opening.is_live() {
            loaded.include(&page)?;
        }
        anchor
            .map(|id| held(&loaded.subscription.snapshot, id))
            .transpose()?
    };
    let Some((cursor, newer)) = anchor else {
        return Ok(loaded);
    };
    if opening.is_live() && newer >= reach {
        return Err(TimelineError::AnchorTooFar);
    }
    for order in [HistoryOrder::Asc, HistoryOrder::Desc] {
        if order == HistoryOrder::Asc && opening.is_live() {
            continue;
        }
        let side = query(Some(&cursor), order, page_size);
        if cached {
            let page = history.cached_page(&side).await?;
            loaded.cached(history, &side, &page, false)?;
        } else {
            loaded.include(&history.page(side).await?)?;
        }
    }
    loaded.cursors.push(cursor);
    Ok(loaded)
}

fn holds_exact(snapshot: &HistorySnapshot, focus: &HistoryCursor) -> Result<bool, TimelineError> {
    let resolved = snapshot.resolve(MessageKey::from_cursor(focus)?)?;
    // resolve also tolerates legacy millisecond read marks. A pin needs its exact wire cursor.
    Ok(resolved
        .index
        .is_some_and(|index| snapshot.messages[index].cursor().as_ref() == Some(focus)))
}

async fn exact(
    history: &HistoryHandle,
    mut loaded: Loaded,
    focus: &HistoryCursor,
    page_size: u8,
) -> Result<Loaded, TimelineError> {
    let older = query(Some(focus), HistoryOrder::Desc, page_size);
    if holds_exact(&loaded.subscription.snapshot, focus)? {
        let page = history.cached_page(&older).await?;
        let before = page.messages.first().and_then(|message| message.cursor());
        let missing_predecessor = before.is_none() && page.has_more;
        loaded.cached(history, &older, &page, missing_predecessor)?;
        loaded.cursors.push(focus.clone());
        if missing_predecessor {
            // Asc(None) would jump across the gap to the oldest run in the entire channel.
            // The forward page includes the target, so only page_size - 1 rows follow it.
            if page_size > 1 {
                let newer = query(Some(focus), HistoryOrder::Asc, page_size - 1);
                loaded.include(&history.cached_page(&newer).await?)?;
            }
        } else {
            let forward = query(before.as_ref(), HistoryOrder::Asc, page_size);
            let page = history.cached_page(&forward).await?;
            loaded.cached(history, &forward, &page, false)?;
        }
        return Ok(loaded);
    }

    // No held chronological target. Fetch forward from the nearest older row so the server
    // must return the exact cursor, including UUID ties. A detached pin alone never suffices.
    let page = history.page(older).await?;
    let before = page.messages.first().and_then(|message| message.cursor());
    if before.is_none() && page.has_more {
        return Err(TimelineError::FocusMissing);
    }
    let forward = history
        .page(query(before.as_ref(), HistoryOrder::Asc, page_size))
        .await?;
    if !forward
        .messages
        .iter()
        .any(|message| message.cursor().as_ref() == Some(focus))
    {
        return Err(TimelineError::FocusMissing);
    }
    loaded.include(&page)?;
    loaded.include(&forward)?;
    Ok(loaded)
}

/// The held anchor and how many cached messages are newer than it.
fn held(snapshot: &HistorySnapshot, anchor: Uuid) -> Result<(HistoryCursor, usize), TimelineError> {
    match snapshot.locate(anchor)? {
        LocatedMessage::Held { index, .. } => Ok((
            snapshot.messages[index]
                .cursor()
                .ok_or(TimelineError::InvalidCursor)?,
            snapshot.messages.len() - 1 - index,
        )),
        LocatedMessage::Deleted => Err(TimelineError::AnchorDeleted),
        LocatedMessage::Unknown => Err(TimelineError::FocusMissing),
    }
}

/// Reconcile each side as it arrives. The weak owner and stop signal ensure a dropped
/// window releases its own requests even if another window shares the same work.
pub(super) fn reconcile(
    owner: &Arc<Owner>,
    requests: Vec<Revalidation>,
    stop: &tokio::sync::watch::Receiver<()>,
) {
    let generation = owner.lock().raw.generation;
    for work in requests {
        observe(Arc::downgrade(owner), generation, work, stop.clone());
    }
}

fn observe(
    weak: Weak<Owner>,
    generation: Generation,
    work: Revalidation,
    stop: tokio::sync::watch::Receiver<()>,
) {
    work.request.on_page(stop.clone(), move |page| {
        let Some(owner) = weak.upgrade() else { return };
        if page.generation != generation
            || owner.session.generation() != generation
            || owner
                .lock()
                .refresh_with_page(&owner.config, Some(&page), None)
                .is_err()
            || !work.then_forward
        {
            return;
        }
        let before = page.messages.first().and_then(|message| message.cursor());
        if before.is_none() && page.has_more {
            return;
        }
        let forward = query(before.as_ref(), HistoryOrder::Asc, owner.config.page_size);
        if let Some(request) = owner.history.revalidate(&forward) {
            let next = Revalidation {
                request,
                then_forward: false,
            };
            observe(weak, generation, next, stop);
        }
    });
}
