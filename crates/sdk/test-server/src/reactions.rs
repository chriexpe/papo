//! Reactions kept as the backend keeps them, for clients that need to see what a reaction does:
//! who added which emoji, the totals and own reactions that follow from it, the event, and the
//! paged list of who reacted. Off until [`TestServer::keep_reactions`], because the fixture
//! otherwise accepts a reaction and changes nothing. Leaves scripted totals to `history_controls`
//! and scripted lists to `operation_requests`, which answers before this does.

use std::collections::BTreeMap;

/// Which emoji a reaction is: exactly one of its fields is set.
pub use papo_api::wire::ReactionRequest;
use papo_api::{
    Uuid,
    gateway::{KnownEvent, ReactUpdateEvent},
    wire::{
        MessageReaction, MessageReactionGroup, MessageReactionList, MessageReactionSummary,
        MessageReactionUser, MessageUserReaction,
    },
};
use serde_json::json;

use crate::{
    Error, TestServer,
    direct_history::may_use,
    history::{History, instant, uuid},
    history_controls::{emit_channel, validate_selector},
    history_query::HistoryQuery,
    response::{Reply, problem},
    server::State,
};

/// The most different emoji that a message takes.
const MAX_KINDS: usize = 20;
/// The most reactions on one page of who reacted.
const PAGE: usize = 100;

/// Why the backend refuses: the HTTP status and the problem's name.
type Refusal = (u16, &'static str);

/// What people added to each message, in the order they did. `None` keeps nothing.
#[derive(Default)]
pub(crate) struct Reactions {
    kept: Option<BTreeMap<Uuid, Vec<Reaction>>>,
    /// Reactions added so far. Each has its own ID and time, both later than the one before.
    added: u32,
}

struct Reaction {
    id: Uuid,
    user: String,
    emoji: ReactionRequest,
    created_at: String,
}

impl Reactions {
    fn of(&self, message: Uuid) -> &[Reaction] {
        self.kept
            .as_ref()
            .and_then(|kept| kept.get(&message))
            .map_or(&[], Vec::as_slice)
    }

    fn add(
        &mut self,
        message: Uuid,
        user: &str,
        emoji: &ReactionRequest,
    ) -> Result<Reply, Refusal> {
        let kept = self.kept.as_mut().ok_or((404, "not-found"))?;
        let kept = kept.entry(message).or_default();
        if let Some(before) = kept.iter().find(|reaction| reaction.is(user, emoji)) {
            return Ok(Reply::json(200, json!(before.receipt(message))));
        }
        let is_new = kept.iter().all(|reaction| reaction.emoji != *emoji);
        if is_new && totals(kept).len() >= MAX_KINDS {
            return Err((409, "reaction-limit-reached"));
        }
        self.added = self.added.saturating_add(1);
        let reaction = Reaction::new(self.added, user, emoji.clone());
        let receipt = json!(reaction.receipt(message));
        kept.push(reaction);
        Ok(Reply::json(201, receipt))
    }

    fn take_back(
        &mut self,
        message: Uuid,
        user: &str,
        emoji: &ReactionRequest,
    ) -> Result<Reply, Refusal> {
        let kept = self.kept.as_mut().and_then(|kept| kept.get_mut(&message));
        let kept = kept.ok_or((404, "not-found"))?;
        let index = kept.iter().position(|reaction| reaction.is(user, emoji));
        kept.remove(index.ok_or((404, "not-found"))?);
        Ok(Reply::empty())
    }
}

impl TestServer {
    /// Keeps reactions from now on, starting from none: a request then changes the message, tells
    /// everyone who can read it, and shows in the list of who reacted. Totals that a script set
    /// before name nobody, and the first change on their message replaces them.
    pub async fn keep_reactions(&self) {
        let mut state = self.state.lock().await;
        state.reactions.kept.get_or_insert_default();
    }

    /// Adds or takes back a reaction as if this account had asked for it.
    /// # Errors
    /// Returns [`Error::Configuration`] unless reactions are kept, for an invalid emoji or message
    /// and for whatever the backend refuses.
    pub async fn react(
        &self,
        user_id: &str,
        message_id: &str,
        emoji: ReactionRequest,
        add: bool,
    ) -> Result<(), Error> {
        let message = uuid(message_id)?;
        let mut state = self.state.lock().await;
        change(&mut state, user_id, message, emoji, add)
            .map(|_| ())
            .map_err(|_| Error::Configuration)
    }
}

/// Answers `/channels/{channel}/messages/{message}/reactions` once reactions are kept.
pub(crate) fn handle(
    state: &mut State,
    method: &str,
    path: &str,
    query: &str,
    user: Option<&str>,
    body: &[u8],
) -> Option<Reply> {
    state.reactions.kept.as_ref()?;
    let fields: Vec<_> = path.trim_matches('/').split('/').collect();
    let ["channels", channel, "messages", message, "reactions"] = fields[..] else {
        return None;
    };
    let reply = match user {
        None => Err((401, "unauthorized")),
        Some(user) => answer(state, method, (channel, message), query, user, body),
    };
    Some(reply.unwrap_or_else(|(status, slug)| problem(status, slug, path)))
}

fn answer(
    state: &mut State,
    method: &str,
    (channel, message): (&str, &str),
    query: &str,
    user: &str,
    body: &[u8],
) -> Result<Reply, Refusal> {
    let message = message
        .parse::<Uuid>()
        .ok()
        .filter(|id| channel_of(&state.history, *id).as_deref() == Some(channel))
        .ok_or((404, "not-found"))?;
    let add = match method {
        "GET" => return list(state, user, channel, message, query),
        "POST" => true,
        "DELETE" => false,
        _ => return Err((405, "invalid-param")),
    };
    let emoji = serde_json::from_slice(body).map_err(|_| (400, "invalid-param"))?;
    change(state, user, message, emoji, add)
}

/// Every success is told to the readers, one that found the reaction there already included.
fn change(
    state: &mut State,
    user: &str,
    message: Uuid,
    emoji: ReactionRequest,
    add: bool,
) -> Result<Reply, Refusal> {
    let channel = channel_of(&state.history, message).ok_or((404, "not-found"))?;
    if !may_use(&state.resources, &state.history, user, &channel) {
        return Err((403, "forbidden"));
    }
    validate_selector(emoji.emoji_id.as_deref(), emoji.unicode.as_deref())
        .map_err(|_| (400, "invalid-param"))?;
    let reply = if add {
        state.reactions.add(message, user, &emoji)?
    } else {
        state.reactions.take_back(message, user, &emoji)?
    };
    let count = draw(state, message, user, &emoji);
    let event = KnownEvent::ReactUpdate(Box::new(ReactUpdateEvent {
        message_id: message.to_string(),
        emoji_id: emoji.emoji_id,
        unicode: emoji.unicode,
        count,
    }));
    emit_channel(state, &channel, event).map_err(|_| (500, "internal"))?;
    Ok(reply)
}

/// Writes what is kept of `message` into the history: its totals and what `user` added. Returns how
/// many people `emoji` has now.
fn draw(state: &mut State, message: Uuid, user: &str, emoji: &ReactionRequest) -> i64 {
    let kept = state.reactions.of(message);
    let totals = totals(kept);
    let count = totals
        .iter()
        .find(|total| total.emoji_id == emoji.emoji_id && total.unicode == emoji.unicode)
        .and_then(|total| total.count)
        .unwrap_or(0);
    // The newest first, as the backend lists an account's own.
    let own = kept
        .iter()
        .rev()
        .filter(|reaction| reaction.user == user)
        .map(Reaction::own)
        .collect();
    if let Some(message) = state.history.message_mut(message) {
        message.reactions = Some(totals);
    }
    state.history.set_own(user, message, own);
    count
}

/// One page of who reacted, all emoji together before they are grouped.
fn list(
    state: &State,
    user: &str,
    channel: &str,
    message: Uuid,
    query: &str,
) -> Result<Reply, Refusal> {
    if !may_use(&state.resources, &state.history, user, channel) {
        return Err((403, "forbidden"));
    }
    let query = HistoryQuery::parse(query).map_err(|status| (status, "invalid-param"))?;
    let mut page = Vec::new();
    for reaction in state.reactions.of(message) {
        let at = instant(&reaction.created_at).map_err(|_| (500, "internal"))?;
        if query.includes((at, reaction.id)) {
            page.push(reaction);
        }
    }
    if !query.ascending {
        page.reverse();
    }
    let has_more = page.len() > PAGE;
    page.truncate(PAGE);
    Ok(Reply::json(
        200,
        json!(MessageReactionList {
            message_id: Some(message.to_string()),
            reactions: Some(groups(&page)),
            has_more: Some(has_more),
        }),
    ))
}

fn channel_of(history: &History, message: Uuid) -> Option<String> {
    history.message(message)?.channel_id.clone()
}

/// How many added each emoji, in the order in which the message first got them.
fn totals(kept: &[Reaction]) -> Vec<MessageReactionSummary> {
    groups(&kept.iter().collect::<Vec<_>>())
        .into_iter()
        .map(|group| MessageReactionSummary {
            emoji_id: group.emoji_id,
            unicode: group.unicode,
            count: group.count,
        })
        .collect()
}

fn groups(reactions: &[&Reaction]) -> Vec<MessageReactionGroup> {
    let mut groups: Vec<(&ReactionRequest, Vec<MessageReactionUser>)> = Vec::new();
    for reaction in reactions {
        let index = groups
            .iter()
            .position(|(emoji, _)| **emoji == reaction.emoji)
            .unwrap_or_else(|| {
                groups.push((&reaction.emoji, Vec::new()));
                groups.len() - 1
            });
        groups[index].1.push(MessageReactionUser {
            id: Some(reaction.id.to_string()),
            user_id: Some(reaction.user.clone()),
            created_at: Some(reaction.created_at.clone()),
        });
    }
    groups
        .into_iter()
        .map(|(emoji, users)| MessageReactionGroup {
            emoji_id: emoji.emoji_id.clone(),
            unicode: emoji.unicode.clone(),
            count: i64::try_from(users.len()).ok(),
            users: Some(users),
        })
        .collect()
}

impl Reaction {
    fn new(ordinal: u32, user: &str, emoji: ReactionRequest) -> Self {
        Self {
            id: Uuid::from_u128(0xb000_0000_0000_4000_8000_0000_0000_0000 + u128::from(ordinal)),
            user: user.to_owned(),
            emoji,
            created_at: format!("2026-03-01T00:00:00.{:06}Z", ordinal.min(999_999)),
        }
    }

    fn is(&self, user: &str, emoji: &ReactionRequest) -> bool {
        self.user == user && self.emoji == *emoji
    }

    fn receipt(&self, message: Uuid) -> MessageReaction {
        MessageReaction {
            message_id: Some(message.to_string()),
            user_id: Some(self.user.clone()),
            emoji_id: self.emoji.emoji_id.clone(),
            unicode: self.emoji.unicode.clone(),
            created_at: Some(self.created_at.clone()),
        }
    }

    fn own(&self) -> MessageUserReaction {
        MessageUserReaction {
            id: Some(self.id.to_string()),
            emoji_id: self.emoji.emoji_id.clone(),
            unicode: self.emoji.unicode.clone(),
        }
    }
}
