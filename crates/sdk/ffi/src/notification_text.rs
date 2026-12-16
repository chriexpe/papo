//! Notification display facts reuse SDK UI authorship/snippet policy; native clients own wording.

use crate::{
    media_source::FfiMediaSource, message::FfiAvatarOwner, message_presentation::FfiSnippet,
};
use papo_sdk_ui as ui;

/// Shared notification destination classification.
#[derive(Clone, uniffi::Enum)]
pub enum FfiNotificationPlace {
    /// Direct conversation; native text need not invent a channel name.
    Direct,
    /// Server channel, with backend name if available.
    Channel {
        /// Current admitted channel name.
        name: Option<String>,
    },
    /// A future shared presentation kind.
    Unsupported,
}

/// Cohesive display facts derived by SDK UI from the policy-admitted delivery only.
#[derive(Clone, uniffi::Record)]
pub struct FfiNotificationText {
    /// Shared sender name, including original external author identity.
    pub sender: Option<String>,
    /// Whose picture stands for the sender; None for a bridged identity the server relays none for.
    pub sender_avatar: Option<FfiAvatarOwner>,
    /// Shared place classification.
    pub place: FfiNotificationPlace,
    /// Admitted source-server name.
    pub server: Option<String>,
    /// Shared one-line preview; absent when notification policy withheld content.
    pub body: Option<FfiSnippet>,
    /// A small picture of the first attachment; absent without a preview and for anything the
    /// timeline would cover (spoiler, sensitive, blocked).
    pub picture: Option<FfiMediaSource>,
}

impl From<ui::NotificationText> for FfiNotificationText {
    fn from(value: ui::NotificationText) -> Self {
        Self {
            sender: value.sender,
            sender_avatar: value.sender_avatar.map(Into::into),
            place: match value.place {
                ui::NotificationPlace::Direct => FfiNotificationPlace::Direct,
                ui::NotificationPlace::Channel(name) => FfiNotificationPlace::Channel { name },
                _ => FfiNotificationPlace::Unsupported,
            },
            server: value.server,
            body: value.body.map(Into::into),
            picture: value.picture.map(Into::into),
        }
    }
}
