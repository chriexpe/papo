//! Ordered channel metadata derived from admitted SDK records. Reading and badges are separate overlays.

use std::sync::Arc;

use futures_util::StreamExt;
use papo_sdk::{Overwrite, ResourceSnapshot, Uuid, permissions::ChannelGrants};
use tokio::sync::watch;

use crate::{
    channel_list::{
        ChannelListItem, ChannelListSubscription, ChannelListUpdate, ChannelRoleAccess,
    },
    resource_list::{self, List},
};

pub(crate) fn subscribe(source: watch::Receiver<Arc<ResourceSnapshot>>) -> ChannelListSubscription {
    let subscription = resource_list::subscribe(source, List::Channels, project);
    ChannelListSubscription {
        version: subscription.version,
        generation: subscription.generation,
        snapshot: subscription.snapshot,
        stream: Box::pin(subscription.stream.map(|update| ChannelListUpdate {
            version: update.version,
            generation: update.generation,
            diffs: update.diffs,
        })),
    }
}

fn project(snapshot: &ResourceSnapshot, id: Uuid) -> ChannelListItem {
    let channel = snapshot
        .channels
        .get(id)
        .expect("channel ID belongs to this immutable table");
    ChannelListItem {
        id,
        name: channel.name.clone(),
        kind: channel.kind,
        position: channel.position,
        parent_id: channel.parent_id,
        topic: channel.topic.clone(),
        created_at: channel.created_at.clone(),
        unread: None,
        badges: None,
        notification_settings: channel.notification_settings.clone(),
        access: channel.permissions.iter().map(access).collect(),
    }
}

fn access(overwrite: &Overwrite) -> ChannelRoleAccess {
    ChannelRoleAccess {
        role: overwrite.key.parsed(),
        grants: ChannelGrants {
            read: overwrite.read_channel,
            send: overwrite.send_messages.unwrap_or(false),
            delete_others: overwrite.delete_messages.unwrap_or(false),
            voice: overwrite.connect_voice.unwrap_or(false),
        },
    }
}

#[cfg(test)]
mod tests;
