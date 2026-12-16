//! Restore one admitted history incarnation for a public handle or a read-mark readback.
//! Channel residency and access policy remain in their canonical stores.

use super::{HistoryError, HistoryHandle, channel::Channel};
use crate::{AccountCache, Generation, Session, Uuid};
use std::sync::{Arc, atomic::Ordering};

impl Session {
    /// Open this account's history once accepted resource evidence in this session grants
    /// `read_channel` (or DM access). Opening restores only this channel's cache; channel
    /// metadata or cached permissions alone never authorize it.
    /// # Errors
    /// Returns `Unverified` before any accepted grant, `AccessUnknown` while permission
    /// evidence is incomplete, `Closed` after a denial, stale generation or sanitized cache
    /// failures.
    pub async fn history(&self, channel: Uuid) -> Result<HistoryHandle, HistoryError> {
        // Allocate before dispatch, so slow restoration of A cannot promote it above a
        // later open of B. A cancelled caller never records an open it didn't receive.
        let order = self
            .client
            .inner
            .history_access
            .fetch_add(1, Ordering::Relaxed);
        let session = self.clone();
        let generation = self.generation();
        let restoring = self.inner.tasks.token();
        let handle = self
            .client
            .dispatch(async move {
                let _restoring = restoring;
                Ok(session.open_history(channel, generation).await)
            })
            .await??;
        let token = self.inner.tasks.token();
        handle.check(generation)?;
        handle
            .channel
            .last_access
            .fetch_max(order, Ordering::Relaxed);
        let session = self.clone();
        self.client.inner.runtime.spawn(async move {
            let _token = token;
            if let Err(error) = session
                .client
                .inner
                .media
                .opened(&session, channel, order)
                .await
            {
                crate::media::report_disk_fault(&session.client, &error);
            }
        });
        Ok(handle)
    }

    async fn open_history(
        &self,
        channel: Uuid,
        generation: Generation,
    ) -> Result<HistoryHandle, HistoryError> {
        self.inner.epochs.validate(generation)?;
        let store = &self.inner.history;
        let connection = store
            .connection
            .read()
            .await
            .clone()
            .ok_or(HistoryError::Unverified)?;
        let channel = store.verified_channel(channel).await?;
        self.restore_history(&channel, &connection.cache, generation)
            .await?;
        channel.opens.fetch_add(1, Ordering::Relaxed);
        Ok(HistoryHandle {
            session: self.clone(),
            channel,
        })
    }

    async fn restore_history(
        &self,
        channel: &Channel,
        cache: &AccountCache,
        generation: Generation,
    ) -> Result<(), HistoryError> {
        self.inner.epochs.validate(generation)?;
        channel.check()?;
        let mut state = channel.state.lock().await;
        state
            .ensure(cache, *channel.id.as_bytes(), generation)
            .await?;
        self.inner
            .epochs
            .apply(generation, || channel.initialize(&state, generation))?
    }

    /// Restore an admitted reading anchor without opening a conversation or changing its LRU.
    pub(crate) async fn history_for_readback(
        &self,
        channel: Uuid,
        cache: &AccountCache,
        generation: Generation,
        incarnation: u64,
    ) -> Result<(HistoryHandle, Arc<super::HistorySnapshot>), HistoryError> {
        let channel = self.inner.history.verified_channel(channel).await?;
        // Once this Arc is captured a later denial can seal only this handle. Before
        // restoring it, reject obsolete work that found a replacement during lookup.
        if self
            .inner
            .reading
            .positions
            .check_writable(channel.id, generation, incarnation)
            .is_some()
        {
            return Err(crate::ClientError::Superseded.into());
        }
        self.restore_history(&channel, cache, generation).await?;
        let snapshot = self
            .inner
            .epochs
            .apply(generation, || channel.subscribe())??
            .snapshot;
        channel.opens.fetch_add(1, Ordering::Relaxed);
        Ok((
            HistoryHandle {
                session: self.clone(),
                channel,
            },
            snapshot,
        ))
    }
}
