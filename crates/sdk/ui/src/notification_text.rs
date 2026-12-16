//! What a notification says, as facts: who sent the message and their picture, where it was
//! sent, which server, and, when the preview policy gave the content, its one-line summary
//! and a picture of its first attachment. The decoded pictures, the words around them
//! ("{author} · #{channel}", "New message"), the server suffix rule and the mentions' names
//! are the client's; which messages notify is `papo-sdk`'s policy.

use papo_sdk::{Attachment, MediaSource, Message, NotificationDelivery, ResourceSnapshot, Uuid};

use crate::{
    AttachmentKind, AuthorIdentity, AvatarOwner, Moderation, display_name, hidden_until_revealed,
    message_content::MessageContent,
    message_snippet::{Snippet, snippet},
};

/// The facts a notification's title and body are made from.
#[derive(Clone, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub struct NotificationText {
    /// The sender's name: a person's nickname else username, a bridged or webhook
    /// identity's own name. None when the account's resources don't name them.
    pub sender: Option<String>,
    /// Whose picture stands for the sender, by the timeline's rule (`AvatarOwner::of_message`):
    /// None for a bridged identity whose picture the server does not relay.
    pub sender_avatar: Option<AvatarOwner>,
    /// Where the message was sent.
    pub place: NotificationPlace,
    /// The server's name, when its resources have one.
    pub server: Option<String>,
    /// The message summed up in one line (`message_snippet`). None when the preview policy
    /// kept the content out: the client then says only that a message came.
    pub body: Option<Snippet>,
    /// A small picture of the message's first attachment when it is a picture, a GIF or a
    /// video: the server's thumbnail, else a picture's original. None without a preview, and
    /// for an attachment the reader must reveal first (a spoiler, or sensitive) or the server
    /// blocked, so a notification never shows what the timeline would cover.
    pub picture: Option<MediaSource>,
}

/// Where a notified message was sent.
#[derive(Clone, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum NotificationPlace {
    /// A direct conversation.
    Direct,
    /// A server channel, by name; None when the resources hold no name for it.
    Channel(Option<String>),
}

/// The facts of `delivery`, named from `resources`, the delivering account's resources.
#[must_use]
pub fn notification_text(
    delivery: &NotificationDelivery,
    resources: &ResourceSnapshot,
) -> NotificationText {
    let message = message_of(delivery);
    let sender = match AuthorIdentity::for_message(&message) {
        AuthorIdentity::Person(user) => resources
            .users
            .get(user)
            .and_then(|user| display_name(user.nickname.as_deref(), user.username.as_deref()))
            .map(str::to_owned),
        AuthorIdentity::External(author) => author.name.filter(|name| !name.is_empty()),
        _ => None,
    };
    let place = if delivery.direct {
        NotificationPlace::Direct
    } else {
        NotificationPlace::Channel(
            resources
                .channels
                .get(delivery.target.channel)
                .and_then(|channel| channel.name.clone()),
        )
    };
    let body = delivery.preview.as_ref().map(|preview| {
        let content = MessageContent::parse(&preview.content);
        snippet(&message, &content)
    });
    let picture = delivery
        .preview
        .as_ref()
        .and_then(|preview| preview.attachments.first())
        .and_then(picture_of);
    NotificationText {
        sender,
        sender_avatar: AvatarOwner::of_message(&message),
        place,
        server: resources
            .server
            .as_ref()
            .and_then(|server| server.name.clone()),
        body,
        picture,
    }
}

/// The picture a notification may show of `attachment`; see [`NotificationText::picture`].
fn picture_of(attachment: &Attachment) -> Option<MediaSource> {
    if hidden_until_revealed(attachment) || Moderation::of(attachment) == Moderation::Blocked {
        return None;
    }
    let id = Uuid::parse_str(attachment.id.as_deref()?).ok()?;
    let kind = AttachmentKind::of(attachment);
    let drawn = matches!(kind, AttachmentKind::Image | AttachmentKind::Gif);
    if attachment.thumbnail_id.is_some() && (drawn || kind == AttachmentKind::Video) {
        Some(MediaSource::Thumbnail(id))
    } else if drawn {
        Some(MediaSource::Attachment(id))
    } else {
        None
    }
}

/// The message as far as `delivery` tells it: always its sender, and its content and files
/// only with a preview, so a snippet never draws on what policy held back.
fn message_of(delivery: &NotificationDelivery) -> Message {
    let preview = delivery.preview.as_ref();
    Message {
        id: Some(delivery.target.message.to_string()),
        channel_id: Some(delivery.target.channel.to_string()),
        author_id: delivery.sender.author.map(|author| author.to_string()),
        webhook_id: delivery.sender.webhook.map(|webhook| webhook.to_string()),
        external_author: delivery.sender.external.clone(),
        content: preview.map(|preview| preview.content.clone()),
        attachments: preview.map(|preview| preview.attachments.clone()),
        ..Message::default()
    }
}

#[cfg(test)]
mod tests {
    //! Notification facts from synthetic deliveries and resources.

    use papo_sdk::{
        AccountId, Generation, NotificationPreview, NotificationSender, NotificationTarget,
        ServerAddress, Uuid,
    };

    use super::*;

    fn id(n: u128) -> Uuid {
        Uuid::from_u128(0x4000 + n)
    }

    fn delivery(preview: Option<NotificationPreview>) -> NotificationDelivery {
        let server = ServerAddress::parse("https://lumen.example.invalid")
            .unwrap()
            .id();
        NotificationDelivery {
            target: NotificationTarget {
                account: AccountId::new(server, id(0)),
                generation: Generation::for_test(1),
                channel: id(2),
                message: id(3),
            },
            sender: NotificationSender {
                author: Some(id(4)),
                ..NotificationSender::default()
            },
            at: None,
            direct: false,
            preview,
            sound: true,
        }
    }

    fn resources() -> ResourceSnapshot {
        let channel = papo_sdk::Channel {
            id: Some(id(2).to_string()),
            r#type: Some("text".into()),
            name: Some("geral".into()),
            permissions: Some(vec![]),
            ..papo_sdk::Channel::default()
        };
        let person = |n: u128, username: &str, nickname: &str| papo_sdk::UserSummary {
            id: Some(id(n).to_string()),
            username: Some(username.into()),
            nickname: nickname.into(),
            roles: Some(vec![]),
            ..papo_sdk::UserSummary::default()
        };
        let mut snapshot = ResourceSnapshot::fixture(
            Generation::for_test(1),
            None,
            vec![channel],
            vec![],
            vec![person(0, "me", ""), person(4, "lia", "Lia")],
            vec![],
            vec![],
            vec![],
            id(0),
        )
        .unwrap();
        snapshot.server = Some(std::sync::Arc::new(papo_sdk::ServerRecord {
            id: id(9),
            name: Some("Lumen".into()),
            icon_format: None,
            owner_id: None,
            public: None,
            owner_username: None,
            created_at: None,
            channel_count: None,
            member_count: None,
            role_count: None,
        }));
        snapshot
    }

    fn preview(content: &str, attachments: Vec<papo_sdk::Attachment>) -> NotificationPreview {
        NotificationPreview {
            content: content.to_owned(),
            attachments,
        }
    }

    #[test]
    fn names_the_sender_channel_and_server_without_a_preview() {
        let text = notification_text(&delivery(None), &resources());
        assert_eq!(text.sender.as_deref(), Some("Lia"));
        assert_eq!(
            text.place,
            NotificationPlace::Channel(Some("geral".to_owned()))
        );
        assert_eq!(text.server.as_deref(), Some("Lumen"));
        assert_eq!(text.body, None);
    }

    #[test]
    fn a_direct_message_names_no_channel() {
        let mut direct = delivery(None);
        direct.direct = true;
        assert_eq!(
            notification_text(&direct, &resources()).place,
            NotificationPlace::Direct
        );
    }

    #[test]
    fn the_body_is_the_reply_snippet() {
        let text = notification_text(
            &delivery(Some(preview("oi **todos**", vec![]))),
            &resources(),
        );
        assert!(matches!(text.body, Some(Snippet::Text(_))));
        let image = papo_sdk::Attachment {
            mime_type: Some("image/png".to_owned()),
            original_file_name: Some("a.png".to_owned()),
            ..papo_sdk::Attachment::default()
        };
        let media = notification_text(&delivery(Some(preview("", vec![image]))), &resources());
        assert_eq!(media.body, Some(Snippet::Image));
    }

    fn attachment(mime: &str, thumbnail: bool) -> papo_sdk::Attachment {
        papo_sdk::Attachment {
            id: Some(id(20).to_string()),
            mime_type: Some(mime.to_owned()),
            original_file_name: Some("f".to_owned()),
            thumbnail_id: thumbnail.then(|| id(21).to_string()),
            ..papo_sdk::Attachment::default()
        }
    }

    fn picture(attachment: papo_sdk::Attachment) -> Option<MediaSource> {
        notification_text(
            &delivery(Some(preview("look", vec![attachment]))),
            &resources(),
        )
        .picture
    }

    #[test]
    fn the_sender_s_picture_is_the_timeline_s_and_needs_no_preview() {
        let text = notification_text(&delivery(None), &resources());
        assert_eq!(text.sender_avatar, Some(AvatarOwner::User(id(4))));
        assert_eq!(text.picture, None);
    }

    #[test]
    fn a_picture_gif_or_video_shows_its_thumbnail_and_a_picture_without_one_itself() {
        let thumbnail = Some(MediaSource::Thumbnail(id(20)));
        assert_eq!(picture(attachment("image/png", true)), thumbnail);
        assert_eq!(picture(attachment("image/gif", true)), thumbnail);
        assert_eq!(picture(attachment("video/mp4", true)), thumbnail);
        assert_eq!(
            picture(attachment("image/jpeg", false)),
            Some(MediaSource::Attachment(id(20)))
        );
        assert_eq!(picture(attachment("video/mp4", false)), None);
        assert_eq!(picture(attachment("application/pdf", true)), None);
    }

    #[test]
    fn a_picture_the_timeline_covers_never_shows() {
        let spoiler = papo_sdk::Attachment {
            spoiler: Some(true),
            ..attachment("image/png", true)
        };
        let sensitive = papo_sdk::Attachment {
            moderation_status: Some("sensitive".to_owned()),
            ..attachment("image/png", true)
        };
        let blocked = papo_sdk::Attachment {
            moderation_status: Some("blocked".to_owned()),
            ..attachment("image/png", true)
        };
        assert_eq!(picture(spoiler), None);
        assert_eq!(picture(sensitive), None);
        assert_eq!(picture(blocked), None);
    }

    #[test]
    fn a_bridged_identity_wins_and_an_unknown_person_is_unnamed() {
        let mut bridged = delivery(None);
        bridged.sender.external = Some(papo_sdk::ExternalAuthor {
            name: Some("Bot".to_owned()),
            ..papo_sdk::ExternalAuthor::default()
        });
        assert_eq!(
            notification_text(&bridged, &resources()).sender.as_deref(),
            Some("Bot")
        );
        let mut stranger = delivery(None);
        stranger.sender.author = Some(id(7));
        assert_eq!(notification_text(&stranger, &resources()).sender, None);
    }
}
