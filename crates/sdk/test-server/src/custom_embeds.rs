//! Custom embeds as the backend stores them, from what an author sent. Checking the input is the
//! backend's, and fetching what it links to is left out: a linked picture is stored without one.

use papo_api::{
    Uuid,
    wire::{
        Attachment, Embed, EmbedAuthor, EmbedField, EmbedFooter, EmbedInput, EmbedMedia,
        EmbedMediaInput,
    },
};

/// The embeds of `message` in the order they were sent. A picture taken from one of its
/// `attachments` leads to that file.
pub(crate) fn stored(
    inputs: Vec<EmbedInput>,
    message: Uuid,
    attachments: &[Attachment],
) -> Vec<Embed> {
    inputs
        .into_iter()
        .zip(1_u128..)
        .map(|(input, number)| Embed {
            id: Some(Uuid::from_u128(message.as_u128() ^ (number << 64)).to_string()),
            source_type: Some("custom".into()),
            fetch_method: Some("manual".into()),
            title: input.title,
            description: input.description,
            url: input.url,
            color: input.color,
            site_name: input.site_name,
            author: input.author.map(|author| EmbedAuthor {
                name: author.name,
                url: author.url,
                ..EmbedAuthor::default()
            }),
            footer: input.footer.map(|footer| EmbedFooter {
                text: footer.text,
                ..EmbedFooter::default()
            }),
            thumbnail: input.thumbnail.map(|media| relayed(media, attachments)),
            image: input.image.map(|media| relayed(media, attachments)),
            video: input.video.map(|media| relayed(media, attachments)),
            fields: input.fields.map(|fields| {
                fields
                    .into_iter()
                    .zip(0_i64..)
                    .map(|(field, position)| EmbedField {
                        position: Some(position),
                        name: Some(field.name),
                        value: Some(field.value),
                        inline: field.inline,
                    })
                    .collect()
            }),
            ..Embed::default()
        })
        .collect()
}

fn relayed(media: EmbedMediaInput, attachments: &[Attachment]) -> EmbedMedia {
    let file = media.attachment_name.and_then(|name| {
        attachments
            .iter()
            .find(|file| file.original_file_name.as_deref() == Some(&name))
    });
    let url = file.map_or(media.url, |file| {
        Some(format!("/media/{}", file.id.as_deref().unwrap_or_default()))
    });
    EmbedMedia {
        url,
        mime_type: media.mime_type,
        size_bytes: file.and_then(|file| file.size_bytes),
        ..EmbedMedia::default()
    }
}
