//! The viewer's thumbnail placement, full decode and remembered dimensions across opens.

use std::sync::Arc;

use papo_sdk_ui::{MediaSize, TimelineItem};
use rune::{Key, Runtime};

use super::{Shell, message_id, message_key, press, settle, with_album_pictures};
use crate::media_store::MediaKey;

fn album(original: Option<(i64, i64)>) -> Runtime<Shell> {
    let mut rt = with_album_pictures();
    rt.update(move |shell, tx| {
        let open = shell.tabs.shown_mut().unwrap();
        let mut item = (*open.items[2]).clone();
        let TimelineItem::Message { message, .. } = &mut item else {
            panic!("expected the album");
        };
        let attachment = &mut Arc::make_mut(message).attachments.as_mut().unwrap()[0];
        attachment.thumbnail_width = Some(384);
        attachment.thumbnail_height = Some(288);
        attachment.width = original.map(|size| size.0);
        attachment.height = original.map(|size| size.1);
        open.items.set(2, Arc::new(item));
        tx.focus(message_key(message_id(3)), true);
    });
    settle(&mut rt);
    rt
}

fn open(rt: &mut Runtime<Shell>) -> MediaKey {
    press(rt, Key::Text("o".to_owned()));
    settle(rt);
    rt.state.viewer.as_ref().unwrap().item().unwrap().key
}

fn full(rt: &mut Runtime<Shell>, key: MediaKey) {
    let images = rune::ImageCache::new(Arc::new(|| {}));
    let image = images.rgba(480, 360, vec![200; 480 * 360 * 4]);
    image.wait().unwrap();
    rt.update(move |shell, _| assert!(shell.viewer_picture_loaded(key, Some(image))));
    settle(rt);
}

#[test]
fn the_original_size_sets_the_opening_target_and_zoom_survives_the_swap() {
    let mut rt = album(Some((480, 360)));
    let key = open(&mut rt);
    let viewer = rt.state.viewer.as_ref().unwrap();
    let placed = viewer.placed(rt.state.viewer_natural(), rt.state.viewer_room);
    assert_eq!(placed.size, [480.0, 360.0]);
    press(&mut rt, Key::Text("+".to_owned()));
    full(&mut rt, key);
    let viewer = rt.state.viewer.as_ref().unwrap();
    assert_eq!(
        viewer.percent(rt.state.viewer_natural(), rt.state.viewer_room),
        125
    );
}

#[test]
fn a_thumbnail_without_original_metadata_starts_small_and_remembers_the_decode() {
    let mut rt = album(None);
    let key = open(&mut rt);
    assert_eq!(rt.state.viewer_natural(), [384.0, 288.0]);
    full(&mut rt, key);
    assert_eq!(rt.state.viewer_natural(), [480.0, 360.0]);
    press(&mut rt, Key::Right);
    assert_eq!(rt.state.viewer_natural(), [1024.0, 768.0]);
    press(&mut rt, Key::Left);
    assert_eq!(rt.state.viewer_natural(), [480.0, 360.0]);
    press(&mut rt, Key::Escape);
    settle(&mut rt);
    rt.update(|_, tx| tx.focus(message_key(message_id(3)), true));
    settle(&mut rt);
    assert_eq!(open(&mut rt), key);
    assert_eq!(rt.state.viewer_natural(), [480.0, 360.0]);
    assert!(rt.state.viewer.as_ref().unwrap().full.is_none());
}

#[test]
fn a_late_timeline_decode_cannot_resize_a_zoomed_preview() {
    let mut rt = album(None);
    let key = open(&mut rt);
    press(&mut rt, Key::Text("+".to_owned()));
    rt.update(move |shell, _| shell.media.remember_original(key, [480.0, 360.0]));
    assert_eq!(rt.state.media.original_px(key), Some([480.0, 360.0]));
    assert_eq!(rt.state.viewer_natural(), [384.0, 288.0]);
    full(&mut rt, key);
    assert_eq!(rt.state.viewer_natural(), [480.0, 360.0]);
    let viewer = rt.state.viewer.as_ref().unwrap();
    assert_eq!(
        viewer.percent(rt.state.viewer_natural(), rt.state.viewer_room),
        100
    );
}

#[test]
fn an_unknown_local_size_does_not_mask_exact_attachment_dimensions() {
    let mut rt = album(Some((480, 360)));
    rt.update(|shell, _| {
        let account = shell.tabs.shown().unwrap().key.account;
        let key = MediaKey::attachment(account, papo_sdk::Uuid::from_u128(0x9001));
        Arc::make_mut(&mut shell.own_sizes).insert(key, MediaSize::Unknown);
    });
    open(&mut rt);
    assert_eq!(rt.state.viewer_natural(), [480.0, 360.0]);
}
