//! Each timeline placement reports its own rectangle. Playback follows the
//! most visible placement of a shared clip, independent of layout order.

use super::{AccountId, HashMap, MediaKey, Videos};
use crate::shell::received_media::shown_share;
use papo_sdk::{Message, Uuid};
use std::collections::HashSet;
use std::sync::Arc;

impl Videos {
    /// A key can stay wanted after one of its messages scrolls away.
    pub(in crate::shell) fn retain_rows(
        &mut self,
        account: AccountId,
        shown: &[(Arc<Message>, bool)],
    ) {
        if self.rects.is_empty() {
            return;
        }
        let rows: HashSet<Uuid> = shown
            .iter()
            .filter(|(_, still)| !still)
            .filter_map(|(message, _)| message.id.as_deref()?.parse().ok())
            .collect();
        self.rects
            .retain(|at, _| at.account != account || rows.contains(&at.message));
    }

    pub(super) fn shares(
        &self,
        conversation: Option<(f32, f32)>,
        samples: Option<(f32, f32)>,
    ) -> HashMap<MediaKey, f32> {
        let mut shares = HashMap::<MediaKey, f32>::new();
        for &(key, rect) in self.rects.values() {
            let span = if crate::showroom::is_sample(key.account) {
                samples
            } else {
                conversation
            };
            if let Some((top, bottom)) = span {
                let share = shares.entry(key).or_default();
                *share = share.max(shown_share(rect, top, bottom));
            }
        }
        shares
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::message_media::received::{MediaAt, MediaSurface};
    use papo_sdk::ServerAddress;

    #[test]
    fn the_most_visible_copy_counts_only_while_its_row_is_present() {
        let mut videos = Videos::default();
        let account = AccountId::new(
            ServerAddress::parse("https://videos.example.invalid")
                .unwrap()
                .id(),
            Uuid::from_u128(1),
        );
        let key = MediaKey::embed_clip(account, Uuid::from_u128(2));
        let first = MediaAt {
            surface: MediaSurface::Timeline,
            account,
            channel: Uuid::from_u128(3),
            message: Uuid::from_u128(4),
            index: 0,
        };
        let second = MediaAt {
            message: Uuid::from_u128(5),
            ..first
        };
        videos.rects.insert(first, (key, [0.0, 0.0, 300.0, 200.0]));
        videos
            .rects
            .insert(second, (key, [0.0, 350.0, 300.0, 200.0]));
        let span = Some((0.0, 400.0));
        assert!((videos.shares(span, None)[&key] - 1.0).abs() < f32::EPSILON);
        let message = Message {
            id: Some(second.message.to_string()),
            ..Message::default()
        };
        videos.retain_rows(account, &[(Arc::new(message), false)]);
        assert!((videos.shares(span, None)[&key] - 0.25).abs() < f32::EPSILON);
    }
}
