//! Live server read marks: the backend's `read_state` tells the account's own connections
//! that its read position in a channel advanced, from another session or this one. The mark
//! is adopted as a reconnect adopts a fetched one; uploads, the reconnect fetch and unresolved
//! lookups stay with `upload`, `reconcile` and `remote_marks`.

use super::{ReadState, UnreadCount, counts, reconcile::save_admitted_mark};
use crate::{
    ClientError, Generation, HistorySnapshot, MessageKey,
    read_points::{ServerReadPoint, UploadedPoint},
    reconcile::ResourceConnection,
    session::SessionInner,
};
use papo_api::{Uuid, gateway::ReadStateEvent};
use std::sync::Arc;

/// One advance the event reports, with the ordering key its message has in history.
struct Advance {
    channel: Uuid,
    server: ServerReadPoint,
    point: MessageKey,
}

impl Advance {
    /// `None` for an entry with an invalid ID or a timestamp history could not order by.
    /// The next reconnect fetches that channel's mark and resolves it.
    fn of(read: &papo_api::gateway::ReadState) -> Option<Self> {
        let point = MessageKey::parse(&read.message_created_at, &read.message_id).ok()?;
        Some(Self {
            channel: read.channel_id.parse().ok()?,
            server: ServerReadPoint {
                message_id: point.message_id,
                recorded_at: Some(read.last_read_at.clone()),
            },
            point,
        })
    }
}

/// Adopts each mark of `event` that is newer than what this account knows for an admitted
/// channel: saved FULL, then published with its counts. A mark the account already holds, or
/// one for a channel it can't read, changes nothing.
/// # Errors
/// `Superseded` when `generation` is no longer current; storage and history errors.
pub(crate) async fn apply(
    session: &SessionInner,
    connection: &ResourceConnection,
    generation: Generation,
    event: &ReadStateEvent,
) -> Result<(), ClientError> {
    let handle = connection.client.session(session.account)?;
    if !std::ptr::eq(Arc::as_ptr(&handle.inner), session) {
        return Err(ClientError::Superseded);
    }
    let _serial = session.reading.serial.lock().await;
    session.epochs.validate(generation)?;
    let mut image = (**session.reading.image.borrow()).clone();
    if image.generation != generation {
        // Reading has not installed this connection's resources; their fetch carries the mark.
        return Ok(());
    }
    let snapshots = session.history.snapshots().await;
    let heads = session.reading.heads.lock().await;
    let mut unresolved = session.reading.unresolved.lock().await;
    let mut changed = false;
    for advance in event.reads.iter().filter_map(Advance::of) {
        let Some(state) = image.channels.get_mut(&advance.channel) else {
            continue;
        };
        if state.uploaded_point >= Some(advance.point) {
            continue;
        }
        let mark = UploadedPoint {
            server: advance.server,
            created_at_us: Some(advance.point.created_at_us),
            known_point: state.uploaded_point.max(Some(advance.point)),
        };
        let incarnation = session.reading.positions.revocation_epoch(advance.channel);
        if !save_admitted_mark(&handle, advance.channel, generation, mark, incarnation).await? {
            continue;
        }
        session.epochs.validate(generation)?;
        state.uploaded_point = state.uploaded_point.max(Some(advance.point));
        // A different unresolved mark may be the newer one (fetched while this event waited
        // in the journal), so only this very message resolves it.
        if unresolved
            .get(&advance.channel)
            .is_some_and(|server| server.message_id == advance.point.message_id)
        {
            unresolved.remove(&advance.channel);
        }
        recount(
            state,
            snapshot_of(&snapshots, advance.channel, generation),
            heads.get(&advance.channel).copied(),
            unresolved.contains_key(&advance.channel),
        )?;
        changed = true;
    }
    drop((heads, unresolved));
    if changed {
        session.reading.publish(session, image).await?;
    }
    Ok(())
}

fn snapshot_of(
    snapshots: &[(Uuid, Arc<HistorySnapshot>)],
    channel: Uuid,
    generation: Generation,
) -> Option<&HistorySnapshot> {
    snapshots
        .iter()
        .find(|(id, snapshot)| *id == channel && snapshot.generation == generation)
        .map(|(_, snapshot)| snapshot.as_ref())
}

/// The counts after the point moved, by the rules `reconcile` uses: exact from a resident
/// history, else only whether the channel's head lies past the point.
fn recount(
    state: &mut ReadState,
    snapshot: Option<&HistorySnapshot>,
    head: Option<MessageKey>,
    unresolved: bool,
) -> Result<(), ClientError> {
    if unresolved {
        counts::unresolved(state);
    } else if let Some(snapshot) = snapshot {
        counts::update(state, snapshot, head).map_err(|_| ClientError::ResourceData)?;
    } else {
        state.unread_count = UnreadCount::AtLeast(u64::from(
            head.is_some_and(|head| Some(head) > state.point()),
        ));
        state.first_unread = None;
    }
    Ok(())
}
