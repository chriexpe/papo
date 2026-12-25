//! Owns what makes a listed direct conversation hold messages: who may use it, its row in
//! `GET /dms`, and the `dm_update` that follows a message. Leaves the listed conversations to
//! `resources`, messages to `history`, and blocks and hidden conversations to scripts.

use std::collections::BTreeSet;

use papo_api::{
    gateway::{DMUpdateEvent, KnownEvent},
    wire::{DirectConversation, DirectConversationList},
};
use serde_json::json;

use crate::{
    Error,
    channel_list::last_message,
    history::History,
    resources::Resources,
    response::{Reply, problem},
    server::State,
};

impl Resources {
    /// Whether messages can belong to `channel`: a channel, or a direct conversation that some
    /// account lists.
    pub(crate) fn holds_messages(&self, channel: &str) -> bool {
        self.channels.contains_key(channel) || !self.direct_members(channel).is_empty()
    }

    /// The accounts that list this direct conversation. Empty for anything else, and for an
    /// identity that a script also gave to a channel: that stays a channel.
    pub(crate) fn direct_members(&self, channel: &str) -> BTreeSet<String> {
        if self.channels.contains_key(channel) {
            return BTreeSet::new();
        }
        self.dms
            .iter()
            .filter(|(_, dms)| dms.iter().any(|dm| dm.id == channel))
            .map(|(user, _)| user.clone())
            .collect()
    }
}

/// Whether `user` may read and write in `channel`: a direct conversation belongs to the accounts
/// that list it, and a script may have denied either kind.
pub(crate) fn may_use(resources: &Resources, history: &History, user: &str, channel: &str) -> bool {
    let is_admitted = resources.channels.contains_key(channel)
        || resources.direct_members(channel).contains(user);
    is_admitted && history.readable(user, channel)
}

pub(crate) fn handle(state: &State, method: &str, path: &str, user: Option<&str>) -> Option<Reply> {
    if method != "GET" || path != "/dms" {
        return None;
    }
    let Some(user) = user else {
        return Some(problem(401, "unauthorized", path));
    };
    let listed = state.resources.dms.get(user);
    let dms = listed
        .into_iter()
        .flatten()
        .map(|dm| row(state, user, dm))
        .collect();
    Some(Reply::json(200, json!(DirectConversationList { dms })))
}

/// The conversation as `user` sees it. What a script set stays wherever the history and the read
/// marks have nothing to say; `unread_count` always stays, because the SDK counts by itself.
pub(crate) fn row(state: &State, user: &str, dm: &DirectConversation) -> DirectConversation {
    let mut row = dm.clone();
    if state.resources.channels.contains_key(&dm.id) {
        return row;
    }
    if let Some(message) = state.history.latest(&dm.id) {
        row.last_message = Some(last_message(&state.resources, message));
    }
    let mark = (user.to_owned(), dm.id.clone());
    if let Some((message, read_at)) = state.resources.read_marks.get(&mark) {
        row.last_read_message = Some(message.clone());
        row.last_read_at = Some(read_at.clone());
    }
    row
}

/// Tells the members of a direct conversation how it stands now, as the backend does after each
/// message. Does nothing for a channel.
pub(crate) fn announce(state: &State, channel: &str) -> Result<(), Error> {
    for user in state.resources.direct_members(channel) {
        let listed = state.resources.dms.get(&user).into_iter().flatten();
        for dm in listed.filter(|dm| dm.id == channel) {
            let dm = row(state, &user, dm);
            crate::controls::emit(
                state,
                Some(&user),
                KnownEvent::DMUpdate(Box::new(DMUpdateEvent { dm })),
            )?;
        }
    }
    Ok(())
}
