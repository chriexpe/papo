//! One authorized embed response supplies two independent cache entries.
//! A broken or absent field never prevents the other from being used.

use super::{MediaData, MediaError, MediaSource};
use papo_api::{
    media::MediaResponse,
    wire::{EmbedMedia, EmbedWithImage},
};

pub(super) enum Download {
    Single(MediaResponse),
    Card(Box<Card<MediaResponse>>),
}

pub(super) struct Card<T> {
    pub(super) image: Result<T, MediaError>,
    pub(super) avatar: Result<T, MediaError>,
}

impl MediaSource {
    /// The second field authorized by the same relay request, at the same revision.
    pub(super) fn companion(&self) -> Option<Self> {
        match self {
            Self::EmbedImage { embed, revision } => Some(Self::EmbedAvatar {
                embed: *embed,
                revision: revision.clone(),
            }),
            Self::EmbedAvatar { embed, revision } => Some(Self::EmbedImage {
                embed: *embed,
                revision: revision.clone(),
            }),
            _ => None,
        }
    }
}

impl Card<MediaData> {
    pub(super) fn for_source(&self, source: &MediaSource) -> Result<MediaData, MediaError> {
        match source {
            MediaSource::EmbedImage { .. } => self.image.clone(),
            MediaSource::EmbedAvatar { .. } => self.avatar.clone(),
            _ => Err(MediaError::InvalidData),
        }
    }
}

impl Card<MediaResponse> {
    pub(super) fn decode(embed: EmbedWithImage, revision: &str) -> Result<Self, MediaError> {
        if embed
            .fetched_at
            .as_deref()
            .or(embed.created_at.as_deref())
            .is_some_and(|actual| !revision.is_empty() && actual != revision)
        {
            return Err(MediaError::Unavailable);
        }
        // Only a stored thumbnail takes precedence over the source image.
        let image = embed
            .thumbnail
            .filter(|thumbnail| thumbnail.mime_type.is_some())
            .or(embed.image);
        Ok(Self {
            image: decode_field(embed.image_data, image),
            avatar: decode_field(
                embed.author_image_data,
                embed.author.and_then(|author| author.media),
            ),
        })
    }
}

fn decode_field(
    encoded: Option<String>,
    media: Option<EmbedMedia>,
) -> Result<MediaResponse, MediaError> {
    use base64::Engine;
    let encoded = encoded.ok_or(MediaError::Unavailable)?;
    let limit = papo_api::media::SMALL_VISUAL_LIMIT_BYTES;
    if encoded.len() > limit.div_ceil(3) * 4 {
        return Err(MediaError::TooLarge);
    }
    let mut bytes = vec![0; (encoded.len().div_ceil(4) * 3).min(limit)];
    let length = base64::engine::general_purpose::STANDARD
        .decode_slice(encoded, &mut bytes)
        .map_err(|error| match error {
            base64::DecodeSliceError::OutputSliceTooSmall => MediaError::TooLarge,
            base64::DecodeSliceError::DecodeError(_) => MediaError::InvalidData,
        })?;
    bytes.truncate(length);
    let mut headers = reqwest::header::HeaderMap::new();
    let content_type = media
        .and_then(|picture| picture.mime_type)
        .filter(|mime| mime.starts_with("image/"))
        .and_then(|mime| reqwest::header::HeaderValue::from_str(&mime).ok());
    if let Some(content_type) = content_type {
        headers.insert(reqwest::header::CONTENT_TYPE, content_type);
    }
    Ok(papo_api::media::MediaResponse {
        status: 200,
        bytes,
        headers,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn invalid_avatar_and_missing_poster_are_isolated() {
        let first = Card::decode(
            EmbedWithImage {
                image_data: Some("aW1hZ2U=".into()),
                author_image_data: Some("!".into()),
                ..EmbedWithImage::default()
            },
            "",
        )
        .unwrap();
        assert_eq!(first.image.unwrap().bytes, b"image");
        assert!(matches!(first.avatar, Err(MediaError::InvalidData)));

        let second = Card::decode(
            EmbedWithImage {
                author_image_data: Some("YXZhdGFy".into()),
                ..EmbedWithImage::default()
            },
            "",
        )
        .unwrap();
        assert_eq!(second.avatar.unwrap().bytes, b"avatar");
        assert!(matches!(second.image, Err(MediaError::Unavailable)));
    }
}
