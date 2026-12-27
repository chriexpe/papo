//! Translation of the shared channel-move rules; no foreign ordering policy.

use papo_sdk_ui as ui;

use crate::{
    channels::{FfiChannelItem, FfiChannelKind},
    error::FfiError,
    identity::parse_uuid,
    operation_result::FfiOperationError,
    operation_wire::FfiChangeChannelPositionRequest,
};

/// Shared equality key for channels that may move past one another.
#[derive(Clone, uniffi::Record)]
pub struct FfiChannelMoveGroup {
    /// Whether the group consists of categories.
    pub category: bool,
    /// Original optional category UUID.
    pub parent: Option<String>,
}

/// Existing desktop sibling grouping for already admitted channel presentation fields.
/// # Errors
/// Refuses a malformed parent UUID.
#[uniffi::export]
pub fn administration_channel_move_group(
    category: bool,
    parent: &Option<String>,
) -> Result<FfiChannelMoveGroup, FfiError> {
    let group = ui::channel_move_group(category, parent.as_deref().map(parse_uuid).transpose()?);
    Ok(FfiChannelMoveGroup {
        category: group.category,
        parent: group.parent.map(|id| id.to_string()),
    })
}

/// The channel or category beside which another one is put.
#[derive(Clone, uniffi::Enum)]
pub enum FfiChannelNeighbour {
    /// Right before this one in the order of the whole server.
    Before {
        /// Channel UUID.
        channel_id: String,
    },
    /// Right after this one in the order of the whole server.
    After {
        /// Channel UUID.
        channel_id: String,
    },
}

impl TryFrom<FfiChannelNeighbour> for ui::ChannelNeighbour {
    type Error = FfiError;

    fn try_from(value: FfiChannelNeighbour) -> Result<Self, Self::Error> {
        Ok(match value {
            FfiChannelNeighbour::Before { channel_id } => Self::Before(parse_uuid(&channel_id)?),
            FfiChannelNeighbour::After { channel_id } => Self::After(parse_uuid(&channel_id)?),
        })
    }
}

/// The request that puts a listed channel beside `neighbour` and into the category `parent_id`, or
/// into none; absent when it is there already. Hand it to `FfiOperations::move_channel`. `channels`
/// is the newest published list: a request made from an older one is refused by the backend.
/// # Errors
/// Refuses a malformed UUID and, with `InvalidInput`, a move that the backend does not know.
#[uniffi::export]
pub fn administration_channel_move(
    channels: &[FfiChannelItem],
    channel_id: &str,
    parent_id: &Option<String>,
    neighbour: FfiChannelNeighbour,
) -> Result<Option<FfiChangeChannelPositionRequest>, FfiOperationError> {
    let places = channels.iter().map(place).collect::<Result<Vec<_>, _>>()?;
    let request = ui::channel_move(
        &places,
        parse_uuid(channel_id)?,
        parent_id.as_deref().map(parse_uuid).transpose()?,
        neighbour.try_into()?,
    )?;
    Ok(request.map(Into::into))
}

fn place(channel: &FfiChannelItem) -> Result<ui::ChannelPlace, FfiError> {
    Ok(ui::ChannelPlace {
        id: parse_uuid(&channel.id)?,
        category: matches!(channel.kind, FfiChannelKind::Category),
        parent: channel.parent_id.as_deref().map(parse_uuid).transpose()?,
        position: channel.position,
    })
}

/// Known initial values of the existing shared Add-role form.
#[derive(Clone, uniffi::Record)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "four independent channel permission inputs"
)]
pub struct FfiNewChannelRoleAccess {
    /// Read channel.
    pub read: bool,
    /// Send messages.
    pub send: bool,
    /// Delete messages.
    pub delete: bool,
    /// Connect to voice.
    pub voice: bool,
}

/// Translates existing shared defaults; it does not dispatch an access update.
#[uniffi::export]
#[must_use]
pub fn new_channel_role_access() -> FfiNewChannelRoleAccess {
    let access = ui::new_channel_role_access();
    FfiNewChannelRoleAccess {
        read: access.read,
        send: access.send,
        delete: access.delete,
        voice: access.voice,
    }
}
