//! After visible pictures settle, warm the SDK cache for the next two rows.
//! No offscreen playback, decoding or speculative full-size attachments.

use std::ops::Range;
use std::time::Duration;

use papo_sdk::{MediaSource, Message};
use papo_sdk_ui::{AttachmentKind, LinkPreview, TimelineItem};
use rune::Tx;
use tokio_util::sync::{CancellationToken, DropGuard};

use super::Shell;
use crate::link_cards;
use crate::media_store::attachment_id;
use crate::timeline::{OpenTimeline, TimelineKey};

const SETTLE_S: f64 = 0.35;
const ROWS: usize = 2;

#[derive(Default)]
pub(super) struct Prefetch {
    window: Option<(TimelineKey, u64)>,
    keys_version: u64,
    visible: Range<usize>,
    older: bool,
    pending: bool,
    due_s: Option<f64>,
    running: Option<DropGuard>,
}

impl Prefetch {
    pub(super) fn visible(&self) -> Range<usize> {
        self.visible.clone()
    }

    pub(super) fn observe(&mut self, open: Option<&OpenTimeline>) {
        let Some(open) = open else {
            *self = Self::default();
            return;
        };
        let visible = super::received_media::visible_span(open);
        self.update((open.key, open.ticket), open.keys_version, visible);
    }

    fn update(&mut self, window: (TimelineKey, u64), keys_version: u64, visible: Range<usize>) {
        if self.window != Some(window) {
            self.older = true;
        } else if self.keys_version == keys_version {
            if visible == self.visible {
                return;
            }
            // Prepending history moves indices without changing scroll direction.
            if visible.start != self.visible.start {
                self.older = visible.start < self.visible.start;
            }
        }
        self.window = Some(window);
        self.keys_version = keys_version;
        self.visible = visible;
        self.pending = !self.visible.is_empty();
        self.due_s = None;
        self.running = None;
    }

    fn next_rows(&self, len: usize) -> impl Iterator<Item = usize> {
        let older = self.visible.end >= len || (self.older && self.visible.start > 0);
        (0..ROWS).filter_map(move |distance| {
            if older {
                self.visible.start.checked_sub(distance + 1)
            } else {
                self.visible.end.checked_add(distance).filter(|i| *i < len)
            }
        })
    }
}

impl Shell {
    pub(super) fn poll_picture_prefetch(&mut self, clock_s: f64, tx: &mut Tx) {
        let plan = &mut self.picture_prefetch;
        if !plan.pending || self.sdk.is_none() {
            return;
        }
        let due = *plan.due_s.get_or_insert(clock_s + SETTLE_S);
        if clock_s < due {
            tx.wake_after(Duration::from_secs_f64(due - clock_s));
            return;
        }
        // Completion of the last visible read wakes the shell again.
        if !self.gif_places.cancels.is_empty() {
            return;
        }
        plan.pending = false;
        let (Some(sdk), Some(open)) = (&self.sdk, self.tabs.shown()) else {
            return;
        };
        if plan.window != Some((open.key, open.ticket)) || plan.keys_version != open.keys_version {
            return;
        }
        let account = open.key.account;
        let previews = self.conversations.settings().link_previews;
        let mut sources = Vec::new();
        for index in plan.next_rows(open.items.len()) {
            if let Some(TimelineItem::Message { message, .. }) =
                open.items.get(index).map(AsRef::as_ref)
                && let Some(source) = first_still(message, previews)
                && !sources.contains(&source)
            {
                sources.push(source);
            }
        }
        if sources.is_empty() {
            return;
        }
        let stop = CancellationToken::new();
        plan.running = Some(stop.clone().drop_guard());
        let pace = self.picture_pace.clone();
        sdk.run(move |client| async move {
            let Ok(session) = client.session(account) else {
                return;
            };
            let media = session.media();
            let warm = async {
                for source in sources {
                    if media.cached(source.clone()).await.is_ok() {
                        continue;
                    }
                    pace.admit().await;
                    if let Err(error) = media.fetch(source).await
                        && pace.recoverable(&error).await
                    {
                        break;
                    }
                }
            };
            tokio::select! {
                biased;
                () = stop.cancelled() => {}
                () = warm => {}
            }
        });
    }
}

/// At most one small still per row, in display order.
fn first_still(message: &Message, previews: bool) -> Option<MediaSource> {
    for attachment in message.attachments.iter().flatten() {
        if attachment.thumbnail_id.is_some()
            && AttachmentKind::of(attachment) == AttachmentKind::Image
            && let Some(id) = attachment_id(attachment)
        {
            return Some(MediaSource::Thumbnail(id));
        }
    }
    link_cards::previews(message, previews)
        .iter()
        .find_map(|preview| {
            let LinkPreview::Card(card) = preview else {
                return None;
            };
            if card.video.is_some() || card.track.is_some() {
                return None;
            }
            // Private galleries cannot be warmed. The thumbnail on the same
            // card would also go unused because the row draws the gallery.
            if card.row_picture_count() > 0 {
                return None;
            }
            let photo = card.picture.as_ref()?;
            if !matches!(photo.source, MediaSource::EmbedImage { .. }) {
                return None;
            }
            (photo.kind == AttachmentKind::Image).then(|| photo.source.clone())
        })
}

#[cfg(test)]
mod tests {
    use super::*;
    use papo_sdk::Uuid;
    use serde_json::json;

    #[test]
    fn direction_follows_scroll_but_survives_history_being_prepended() {
        let mut plan = Prefetch::default();
        let key = TimelineKey {
            account: crate::showroom::account(),
            channel: Uuid::nil(),
        };
        let rows = |p: &Prefetch| p.next_rows(20).collect::<Vec<_>>();
        plan.update((key, 1), 1, 16..20);
        assert_eq!(rows(&plan), [15, 14]);
        plan.update((key, 1), 1, 2..6);
        assert_eq!(rows(&plan), [1, 0]);
        plan.update((key, 1), 2, 8..12);
        assert_eq!(rows(&plan), [7, 6]);
        plan.update((key, 1), 2, 9..13);
        assert_eq!(rows(&plan), [13, 14]);
        plan.update((key, 1), 2, 15..19);
        assert_eq!(rows(&plan), [19]);
        plan.update((key, 1), 2, 16..20);
        assert_eq!(rows(&plan), [15, 14]);
    }

    #[test]
    fn a_changed_viewport_cancels_prefetch_even_when_new_rows_have_the_same_indices() {
        let key = TimelineKey {
            account: crate::showroom::account(),
            channel: Uuid::nil(),
        };
        let mut plan = Prefetch::default();
        plan.update((key, 1), 1, 3..5);
        let token = CancellationToken::new();
        plan.running = Some(token.clone().drop_guard());
        plan.update((key, 1), 1, 3..5);
        assert!(!token.is_cancelled());
        plan.update((key, 1), 2, 3..5);
        assert!(token.is_cancelled());
        assert!(plan.pending);
    }

    #[test]
    fn prefetch_skips_video_posters_and_full_attachments_and_respects_hidden_cards() {
        let id = Uuid::from_u128(7);
        let mut message = json!({
            "attachments": [{"id": id.to_string(), "mime_type":"image/jpeg", "size_bytes":5000}],
            "embeds": [{
                "id": id.to_string(), "fetch_method":"opengraph","url":"https://example.invalid/post",
                "thumbnail":{"mime_type":"image/webp","width":240,"height":320}
            }]
        });
        let parsed = |v: &serde_json::Value| serde_json::from_value::<Message>(v.clone()).unwrap();
        assert_eq!(first_still(&parsed(&message), false), None);
        assert!(matches!(
            first_still(&parsed(&message), true),
            Some(MediaSource::EmbedImage { .. })
        ));
        message["embeds"][0]["url"] = json!("https://x.com/demo/status/123");
        message["embeds"][0]["pictures"] = json!([{
            "id": Uuid::from_u128(9).to_string(), "mime_type": "image/webp"
        }]);
        assert_eq!(first_still(&parsed(&message), true), None);
        message["embeds"][0]["pictures"] = json!([]);
        message["embeds"][0]["video"] = json!({"mime_type":"video/mp4","width":240,"height":320});
        assert_eq!(first_still(&parsed(&message), true), None);
        message["attachments"][0]["thumbnail_id"] = json!(Uuid::from_u128(8).to_string());
        assert_eq!(
            first_still(&parsed(&message), true),
            Some(MediaSource::Thumbnail(id))
        );
    }
}
