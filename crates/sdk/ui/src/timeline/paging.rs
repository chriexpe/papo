//! Window-local pagination and cancellation cleanup; canonical page validation/merging remains in the SDK.

use super::{Owner, Timeline, TimelineDirection, TimelineError, TimelineItem};
use papo_sdk::{Generation, HistoryGap, HistoryOrder, HistoryQuery};
use std::sync::Arc;

/// Metadata about one completed page; contents remain in the observable window.
pub struct TimelinePage {
    /// Epoch that accepted the canonical page.
    pub generation: Generation,
    /// Number of messages returned, including any already cached by another window.
    pub message_count: usize,
    /// More history may exist in this direction, including across a gap.
    pub has_more: bool,
}

struct Loading {
    owner: Arc<Owner>,
    index: usize,
    finished: bool,
}
impl Drop for Loading {
    fn drop(&mut self) {
        if self.finished {
            return;
        }
        let mut state = self.owner.lock();
        if !state.loading[self.index] {
            return;
        }
        let _ = state.refresh_with_page(&self.owner.config, None, Some(self.index));
    }
}

impl Timeline {
    /// Extend only this handle's oldest/newest bound. The other handles' windows are unchanged.
    /// Loading is observable until completion or cancellation; fetching never acknowledges reading.
    /// # Errors
    /// Returns busy, closure, stale generation, transport or cache failures.
    pub async fn paginate(
        &self,
        direction: TimelineDirection,
    ) -> Result<TimelinePage, TimelineError> {
        self.page_at(None, direction).await
    }

    /// Fill an explicit gap currently displayed in this window. Its exact cursor is validated
    /// against current items; callers cannot use an unrelated channel's detached cursor here.
    /// # Errors
    /// Returns stale gap, busy, closure, generation, transport or storage failures.
    pub async fn fill_gap(&self, gap: &HistoryGap) -> Result<TimelinePage, TimelineError> {
        let direction = if gap.order == HistoryOrder::Desc {
            TimelineDirection::Older
        } else {
            TimelineDirection::Newer
        };
        self.page_at(Some(gap), direction).await
    }

    async fn page_at(
        &self,
        gap: Option<&HistoryGap>,
        direction: TimelineDirection,
    ) -> Result<TimelinePage, TimelineError> {
        let index = usize::from(direction == TimelineDirection::Newer);
        let (cursor, generation) = {
            let mut state = self.inner.lock();
            state.refresh(&self.inner.config)?;
            let cursor = if let Some(gap) = gap {
                let present = state.publisher.items.iter().any(
                    |item| matches!(item.as_ref(), TimelineItem::Gap(current) if current == gap),
                );
                if !present {
                    return Err(TimelineError::StaleSnapshot);
                }
                Some(gap.cursor.clone())
            } else {
                match direction {
                    TimelineDirection::Older => state.older_cursor.clone(),
                    TimelineDirection::Newer => state.newer_cursor.clone(),
                }
            };
            if state.loading[index] {
                return Err(TimelineError::Busy);
            }
            state.loading[index] = true;
            if let Err(error) = state.reproject(&self.inner.config, false) {
                state.loading[index] = false;
                return Err(error);
            }
            (cursor, state.raw.generation)
        };
        let mut loading = Loading {
            owner: Arc::clone(&self.inner),
            index,
            finished: false,
        };
        let page = self
            .inner
            .history
            .page(HistoryQuery {
                cursor: cursor.as_ref(),
                order: direction.order(),
                limit: Some(self.inner.config.page_size),
            })
            .await?;
        {
            let mut state = self.inner.lock();
            if page.generation != generation || generation != self.inner.session.generation() {
                return Err(TimelineError::StaleSnapshot);
            }
            state.refresh_with_page(&self.inner.config, Some(&page), Some(index))?;
            loading.finished = true;
        }
        Ok(TimelinePage {
            generation: page.generation,
            message_count: page.messages.len(),
            has_more: page.has_more,
        })
    }
}
