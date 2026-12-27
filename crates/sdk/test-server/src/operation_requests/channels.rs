//! What a request makes of the channels, as the backend carries it out: names are taken once, a new
//! channel comes last, and the others make room for one that moves. Nobody hears of it until
//! [`TestServer::announce_channels`]. Permission denials are supplied by explicit HTTP scripts.

use papo_api::{
    gateway::KnownEvent,
    wire::{Channel, ChannelPermissionEntry},
};
use serde_json::{Value, json};

use crate::{
    TestServer,
    controls::{channel_create, channel_delete, channel_update, emit, remove_channel},
    resources::{CREATED_AT, Resources},
    response::{Reply, problem},
    server::State,
};

const CATEGORY: &str = "category";

impl TestServer {
    /// From now on everyone hears of a channel that a request creates, changes, moves or deletes, and
    /// of who may do what in it, as from the backend. Until then such a change is taken in silence.
    pub async fn announce_channels(&self) {
        self.state.lock().await.operations.announces_channels = true;
    }
}

pub(super) fn relevant(method: &str, path: &str) -> bool {
    (method == "POST" && path == "/channels")
        || (matches!(method, "PUT" | "DELETE") && path.starts_with("/channels/"))
}

pub(super) fn handle(
    state: &mut State,
    method: &str,
    path: &str,
    parts: &[&str],
    body: &Value,
) -> Option<Reply> {
    let changed = match (method, parts) {
        ("POST", ["channels"]) => create(state, body),
        ("PUT", ["channels", id]) => rename(&mut state.resources, id, body),
        ("DELETE", ["channels", id]) => delete(state, id),
        ("PUT", ["channels", id, "change_position"]) => {
            change_position(&mut state.resources, id, body)
        }
        ("PUT", ["channels", id, "permissions", role]) => {
            overwrite(&mut state.resources, id, role, body)
        }
        ("DELETE", ["channels", id, "role", role]) => {
            remove_overwrite(&mut state.resources, id, role)
        }
        _ => return None,
    };
    Some(match changed {
        Ok((reply, event)) => {
            if state.operations.announces_channels {
                // An event of names and numbers always encodes.
                let _ = emit(state, None, event);
            }
            reply
        }
        Err(refusal) => refusal.reply(path),
    })
}

/// The answer to a request that was carried out, and what everyone hears of it.
type Changed = (Reply, KnownEvent);

/// Why a request changes nothing.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Refusal {
    Invalid,
    NotFound,
    NameTaken,
    /// The channel is not where the request says it was.
    Moved,
}

impl Refusal {
    fn reply(self, path: &str) -> Reply {
        match self {
            Self::Invalid => problem(400, "invalid-param", path),
            Self::NotFound => problem(404, "not-found", path),
            Self::NameTaken => problem(409, "channel-name-taken", path),
            Self::Moved => problem(409, "channel-position-conflict", path),
        }
    }
}

/// Leaves a new channel open: `access_roles` is not looked at.
fn create(state: &mut State, body: &Value) -> Result<Changed, Refusal> {
    let kind = body["type"].as_str().unwrap_or("text");
    let name = free_name(&state.resources, None, body)?;
    let parent = match body["parent_id"].as_str() {
        None | Some("") => None,
        Some(_) if kind == CATEGORY => return Err(Refusal::Invalid),
        Some(parent) => Some(category(&state.resources, parent)?),
    };
    let last = state
        .resources
        .channels
        .values()
        .filter_map(|channel| channel.position)
        .max();
    let id = state.operations.id();
    let channel = Channel {
        id: Some(id.clone()),
        name: Some(name),
        r#type: Some(kind.to_owned()),
        topic: topic(body),
        parent_id: parent,
        position: Some(last.unwrap_or(0) + 1),
        // The pinned `GET /channels` always serializes an overwrite list.
        permissions: Some(Vec::new()),
        created_at: Some(CREATED_AT.into()),
        ..Channel::default()
    };
    let event = channel_create(&channel, &id);
    let reply = Reply::json(201, json!(channel));
    state.resources.channels.insert(id, channel);
    Ok((reply, event))
}

fn rename(resources: &mut Resources, id: &str, body: &Value) -> Result<Changed, Refusal> {
    let name = free_name(resources, Some(id), body)?;
    let channel = channel(resources, id)?;
    channel.name = Some(name);
    // Without one the backend keeps what is there.
    if body["topic"].is_string() {
        channel.topic = topic(body);
    }
    Ok((
        Reply::json(200, json!(channel)),
        channel_update(channel, id),
    ))
}

fn delete(state: &mut State, id: &str) -> Result<Changed, Refusal> {
    if remove_channel(state, id) {
        Ok((Reply::empty(), channel_delete(id)))
    } else {
        Err(Refusal::NotFound)
    }
}

/// Moves the channels between the old place and the new one by one place, and leaves the rest. A
/// `parent_id` that is absent keeps the category, and an empty one takes the channel out of it.
fn change_position(resources: &mut Resources, id: &str, body: &Value) -> Result<Changed, Refusal> {
    let (Some(from), Some(to)) = (body["old_position"].as_i64(), body["new_position"].as_i64())
    else {
        return Err(Refusal::Invalid);
    };
    let moved = channel(resources, id)?;
    if moved.position != Some(from) {
        return Err(Refusal::Moved);
    }
    let kept_parent = moved.parent_id.clone();
    let is_category = moved.r#type.as_deref() == Some(CATEGORY);
    let parent = match body["parent_id"].as_str() {
        None => kept_parent,
        Some("") => None,
        Some(_) if is_category => return Err(Refusal::Invalid),
        Some(parent) => Some(category(resources, parent)?),
    };
    let count = i64::try_from(resources.channels.len()).unwrap_or(i64::MAX);
    if !(1..=count).contains(&to) {
        return Err(Refusal::Invalid);
    }
    for position in resources
        .channels
        .values_mut()
        .filter_map(|channel| channel.position.as_mut())
    {
        if from < *position && *position <= to {
            *position -= 1;
        } else if to <= *position && *position < from {
            *position += 1;
        }
    }
    let moved = channel(resources, id)?;
    moved.position = Some(to);
    moved.parent_id = parent;
    Ok((Reply::json(200, json!(moved)), channel_update(moved, id)))
}

fn overwrite(
    resources: &mut Resources,
    id: &str,
    role: &str,
    body: &Value,
) -> Result<Changed, Refusal> {
    let channel = channel(resources, id)?;
    let permissions =
        serde_json::from_value(body["permissions"].clone()).map_err(|_| Refusal::Invalid)?;
    let entries = channel.permissions.get_or_insert_default();
    entries.retain(|entry| entry.role_id.as_deref() != Some(role));
    entries.push(ChannelPermissionEntry {
        role_id: Some(role.into()),
        permissions: Some(permissions),
        ..ChannelPermissionEntry::default()
    });
    // The backend lists them by role.
    entries.sort_by(|one, other| one.role_id.cmp(&other.role_id));
    let reply = json!({"channel_id": id, "role_id": role, "permissions": body["permissions"]});
    Ok((Reply::json(200, reply), channel_update(channel, id)))
}

fn remove_overwrite(resources: &mut Resources, id: &str, role: &str) -> Result<Changed, Refusal> {
    let channel = channel(resources, id)?;
    channel
        .permissions
        .get_or_insert_default()
        .retain(|entry| entry.role_id.as_deref() != Some(role));
    Ok((Reply::empty(), channel_update(channel, id)))
}

fn channel<'a>(resources: &'a mut Resources, id: &str) -> Result<&'a mut Channel, Refusal> {
    resources.channels.get_mut(id).ok_or(Refusal::NotFound)
}

/// The ID again, when it is a category's.
fn category(resources: &Resources, id: &str) -> Result<String, Refusal> {
    match resources.channels.get(id) {
        Some(channel) if channel.r#type.as_deref() == Some(CATEGORY) => Ok(id.to_owned()),
        _ => Err(Refusal::NotFound),
    }
}

/// The name that the request gives, unless a channel other than `own` has it.
fn free_name(resources: &Resources, own: Option<&str>, body: &Value) -> Result<String, Refusal> {
    let name = body["name"]
        .as_str()
        .filter(|name| (1..=32).contains(&name.chars().count()))
        .ok_or(Refusal::Invalid)?;
    let is_taken = resources
        .channels
        .iter()
        .any(|(id, channel)| own != Some(id) && channel.name.as_deref() == Some(name));
    if is_taken {
        return Err(Refusal::NameTaken);
    }
    Ok(name.to_owned())
}

/// An empty topic is none.
fn topic(body: &Value) -> Option<String> {
    body["topic"]
        .as_str()
        .filter(|topic| !topic.is_empty())
        .map(str::to_owned)
}

#[cfg(test)]
mod tests;
