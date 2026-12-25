//! Pins that a client asks for, as the backend answers them: the pin is kept, everyone who can read
//! the channel is told, and `GET /channels/{id}/pinned` lists it. Leaves pins at an exact time to
//! `history_controls`, the list to `history_http`, and who may pin to the backend: a request passes
//! for everyone who may read, and [`TestServer::let_pin`] only gives an account the role that
//! clients look for.

use papo_api::{
    Uuid,
    gateway::{KnownEvent, MessagePinEvent, RoleAddEvent},
    wire::{PinnedMessage, Role, RolePermissions, RoleSummary},
};
use serde_json::json;

use crate::{
    Error, TestServer,
    controls::emit,
    direct_history::may_use,
    history::uuid,
    history_controls::emit_channel,
    response::{Reply, problem},
    server::State,
};

/// The time of the first pin that names none: 1 April 2026, in nanoseconds since 1970.
const FIRST_PIN_NS: i128 = 1_775_001_600_000_000_000;
/// The distance to the next one, the smallest that the backend's timestamps can tell apart.
const NEXT_PIN_NS: i128 = 1_000;

const PIN_ROLE: &str = "40000000-0000-4000-8000-0000000000f1";
const PIN_ROLE_NAME: &str = "Pins";

/// Why the backend refuses: the HTTP status and the problem's name.
type Refusal = (u16, &'static str);

/// Whether a request changed something. The backend tells the readers only then.
enum Change {
    Pinned { is_new: bool, at_ns: i128 },
    Unpinned,
}

impl TestServer {
    /// Pins a message as the newest one of all, or takes its pin away, as if somebody had asked.
    /// # Errors
    /// Returns [`Error::Configuration`] for a missing message and for whatever the backend refuses.
    pub async fn pin(&self, message_id: &str, is_pinned: bool) -> Result<(), Error> {
        let message = uuid(message_id)?;
        let mut state = self.state.lock().await;
        change(&mut state, message, is_pinned)
            .map(|_| ())
            .map_err(|_| Error::Configuration)
    }

    /// Gives an account a role that may pin and nothing else, and announces it.
    /// # Errors
    /// Returns [`Error::Configuration`] for an unknown account.
    pub async fn let_pin(&self, user_id: &str) -> Result<(), Error> {
        let mut state = self.state.lock().await;
        let resources = &mut state.resources;
        let profile = resources
            .profiles
            .get_mut(user_id)
            .ok_or(Error::Configuration)?;
        let assigned = profile.roles.get_or_insert_default();
        assigned.retain(|role| role.id.as_deref() != Some(PIN_ROLE));
        assigned.push(RoleSummary {
            id: Some(PIN_ROLE.into()),
            name: Some(PIN_ROLE_NAME.into()),
            ..RoleSummary::default()
        });
        resources
            .roles
            .retain(|role| role.id.as_deref() != Some(PIN_ROLE));
        resources.roles.push(Role {
            id: Some(PIN_ROLE.into()),
            name: Some(PIN_ROLE_NAME.into()),
            permissions: Some(RolePermissions {
                pin_message: Some(true),
                ..RolePermissions::default()
            }),
            ..Role::default()
        });
        let event = KnownEvent::RoleAdd(Box::new(RoleAddEvent {
            user_id: user_id.into(),
            role_id: PIN_ROLE.into(),
        }));
        emit(&state, None, event)
    }
}

/// Answers `/channels/{channel}/messages/{message}/pin`.
pub(crate) fn handle(
    state: &mut State,
    method: &str,
    path: &str,
    user: Option<&str>,
) -> Option<Reply> {
    let fields: Vec<_> = path.trim_matches('/').split('/').collect();
    let ["channels", channel, "messages", message, "pin"] = fields[..] else {
        return None;
    };
    let is_pinned = match method {
        "POST" => true,
        "DELETE" => false,
        _ => return None,
    };
    let reply = user
        .ok_or((401, "unauthorized"))
        .and_then(|user| answer(state, (channel, message), is_pinned, user));
    Some(reply.unwrap_or_else(|(status, slug)| problem(status, slug, path)))
}

fn answer(
    state: &mut State,
    (channel, message): (&str, &str),
    is_pinned: bool,
    user: &str,
) -> Result<Reply, Refusal> {
    let message: Uuid = message.parse().map_err(|_| (404, "not-found"))?;
    if channel_of(state, message)? != channel {
        return Err((404, "not-found"));
    }
    if !may_use(&state.resources, &state.history, user, channel) {
        return Err((403, "forbidden"));
    }
    match change(state, message, is_pinned)? {
        Change::Unpinned => Ok(Reply::empty()),
        Change::Pinned { is_new, at_ns } => Ok(Reply::json(
            if is_new { 201 } else { 200 },
            json!(PinnedMessage {
                channel_id: Some(channel.into()),
                message_id: Some(message.to_string()),
                pinned_by: Some(user.into()),
                pinned_at: Some(timestamp(at_ns).ok_or((500, "internal"))?),
            }),
        )),
    }
}

fn change(state: &mut State, message: Uuid, is_pinned: bool) -> Result<Change, Refusal> {
    let channel = channel_of(state, message)?;
    let before = state.history.pinned_at(message);
    let change = match (is_pinned, before) {
        (true, Some(at_ns)) => {
            return Ok(Change::Pinned {
                is_new: false,
                at_ns,
            });
        }
        (true, None) => {
            let newest = state.history.newest_pin();
            let at_ns = newest.map_or(FIRST_PIN_NS, |newest| newest + NEXT_PIN_NS);
            let kept = state.history.pin(message, Some(at_ns));
            kept.map_err(|_| (409, "pinned-limit-reached"))?;
            Change::Pinned {
                is_new: true,
                at_ns,
            }
        }
        (false, Some(_)) => {
            let removed = state.history.pin(message, None);
            removed.map_err(|_| (404, "not-found"))?;
            Change::Unpinned
        }
        (false, None) => return Err((404, "not-found")),
    };
    let event = KnownEvent::MessagePin(Box::new(MessagePinEvent {
        message_id: message.to_string(),
        is_pinned,
    }));
    emit_channel(state, &channel, event).map_err(|_| (500, "internal"))?;
    Ok(change)
}

fn channel_of(state: &State, message: Uuid) -> Result<String, Refusal> {
    state
        .history
        .message(message)
        .and_then(|message| message.channel_id.clone())
        .ok_or((404, "not-found"))
}

fn timestamp(at_ns: i128) -> Option<String> {
    let at = chrono::DateTime::from_timestamp_nanos(i64::try_from(at_ns).ok()?);
    Some(at.to_rfc3339_opts(chrono::SecondsFormat::Micros, true))
}
