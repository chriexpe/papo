//! A person's video the server paused for your connection (`docs/design.md` §17.2): every view of
//! it says so, at once and until it comes back. No SDK runs: the tests post the SDK's call views.

use std::time::{Duration, Instant};

use papo_sdk::{Uuid, VideoKind};
use papo_sdk_ui::{ActiveCallView, ClientCall, ParticipantVideoBinding};
use rune::Runtime;

use super::call_camera::{call, poll_until_changed, post, their_frame, with_camera};
use super::call_video_interest::call_view;
use super::calls::open_hangout;
use super::composer::channel_id;
use super::navigation::click;
use super::{FRAME_S, Shell, tree};
use crate::channel_pane::channel_key;
use crate::shell::call_floating::FLOATING_VIDEO_KEY;

const PAUSED: &str = "Video paused: weak connection";

/// The client's call receiving person 2's `kind`, paused or not.
fn receiving(kind: VideoKind, paused: bool) -> ActiveCallView {
    let ClientCall::Active(mut view) = call(7, false, kind == VideoKind::Camera) else {
        unreachable!("an active call");
    };
    for participant in &mut view.participants {
        if participant.user == Uuid::from_u128(2) {
            participant.video_tracks = vec![ParticipantVideoBinding {
                track_id: "papo-video-0".to_owned(),
                kind,
                destination_id: None,
                paused,
            }];
            if let Some(device) = participant.device.as_mut() {
                device.screen_sharing = kind == VideoKind::Screen;
            }
        }
    }
    view
}

/// The call lost its connection and is getting it back.
fn reconnecting(mut view: ActiveCallView) -> ActiveCallView {
    view.transport = papo_sdk::MediaTransportState::Disconnected;
    view
}

/// `call` with the cameras of all of `people` paused.
fn cameras_paused(call: ClientCall, people: &[u128]) -> ActiveCallView {
    let ClientCall::Active(mut view) = call else {
        unreachable!("an active call");
    };
    for participant in &mut view.participants {
        if people.contains(&participant.user.as_u128()) {
            participant.video_tracks = vec![ParticipantVideoBinding {
                track_id: format!("papo-video-{}", participant.user.as_u128()),
                kind: VideoKind::Camera,
                destination_id: None,
                paused: true,
            }];
        }
    }
    view
}

/// The box drawn for `key`: x, y, width, height.
fn drawn(rt: &Runtime<Shell>, key: &str) -> [f32; 4] {
    rt.presented(key).expect("the element is drawn").0
}

fn camera_tile(person: u128) -> String {
    format!("call-tile-{}", Uuid::from_u128(person))
}

fn post_view(rt: &mut Runtime<Shell>, view: ActiveCallView) {
    post(rt, ClientCall::Active(view));
}

/// Person 2's camera on the stage, with a picture.
fn watching_their_camera() -> Runtime<Shell> {
    let (mut rt, _inbox) = with_camera(true);
    open_hangout(&mut rt);
    post_view(&mut rt, receiving(VideoKind::Camera, false));
    rt.update(|shell, tx| {
        shell.poll_call_videos(0.0, tx);
    });
    their_frame(&mut rt, 64, 36);
    poll_until_changed(&mut rt);
    rt
}

/// Long enough without a frame for a camera's picture to be stuck.
fn without_frames_for_a_while(rt: &mut Runtime<Shell>) {
    rt.state.instants = || Instant::now() + Duration::from_secs(3);
    rt.update(|shell, tx| {
        shell.poll_call_videos(0.0, tx);
    });
    rt.frame(FRAME_S);
}

#[test]
fn a_paused_camera_says_so_at_once_and_until_it_is_sent_again() {
    let mut rt = watching_their_camera();
    assert!(!tree(&rt).contains(PAUSED));

    post_view(&mut rt, receiving(VideoKind::Camera, true));
    assert!(tree(&rt).contains(PAUSED), "{}", tree(&rt));
    // Its picture gets stuck meanwhile: still paused, which says why.
    without_frames_for_a_while(&mut rt);
    assert_eq!(tree(&rt).matches("eak connection").count(), 1);
    assert!(tree(&rt).contains(PAUSED));

    post_view(&mut rt, receiving(VideoKind::Camera, false));
    assert!(!tree(&rt).contains(PAUSED), "{}", tree(&rt));
}

#[test]
fn a_paused_share_says_so_even_before_its_first_picture() {
    let (mut rt, _inbox) = with_camera(true);
    open_hangout(&mut rt);
    post_view(&mut rt, receiving(VideoKind::Screen, true));
    assert!(tree(&rt).contains(PAUSED), "{}", tree(&rt));
}

#[test]
fn a_camera_turned_off_while_paused_says_nothing() {
    let (mut rt, _inbox) = with_camera(true);
    open_hangout(&mut rt);
    // Your own camera keeps the video stage, so their tile is still drawn.
    let ClientCall::Active(mut view) = call(7, true, false) else {
        unreachable!("an active call");
    };
    for participant in &mut view.participants {
        if participant.user == Uuid::from_u128(2) {
            participant.video_tracks = receiving(VideoKind::Camera, true)
                .participants
                .into_iter()
                .find(|other| other.user == participant.user)
                .expect("person 2")
                .video_tracks;
        }
    }
    post_view(&mut rt, view);
    assert!(rt.find(&camera_tile(2)).is_some(), "{}", tree(&rt));
    assert!(!tree(&rt).contains(PAUSED), "{}", tree(&rt));
}

#[test]
fn a_tile_beside_a_share_holds_all_the_words() {
    let (mut rt, _inbox) = with_camera(true);
    open_hangout(&mut rt);
    let sharing = call_view(7, false, &[2, 3], &[2, 3], &[2], &[], &[]);
    post_view(&mut rt, cameras_paused(sharing, &[2, 3]));
    let tile = drawn(&rt, &camera_tile(3));
    assert!(tile[2] < 130.0, "a small one: {tile:?}");
    let words: Vec<_> = rt
        .elements()
        .into_iter()
        .filter(|element| element.text.as_deref() == Some(PAUSED))
        .collect();
    assert_eq!(words.len(), 2, "{}", tree(&rt));
    for words in &words {
        assert!(!words.text_cut, "cut by itself: {:?}", words.rect);
        assert_eq!(words.rect, words.visible, "cut by the tile");
    }
}

#[test]
fn a_lost_connection_is_said_before_a_pause() {
    let mut rt = watching_their_camera();
    let said = |rt: &Runtime<Shell>| tree(rt).matches("Reconnecting").count();
    post_view(&mut rt, reconnecting(receiving(VideoKind::Camera, false)));
    let by_the_stage = said(&rt);
    post_view(&mut rt, reconnecting(receiving(VideoKind::Camera, true)));
    assert_eq!(said(&rt), by_the_stage + 1, "{}", tree(&rt));
    assert!(!tree(&rt).contains(PAUSED), "{}", tree(&rt));

    // The floating video too.
    click(&mut rt, &channel_key(&channel_id(1)));
    rt.frame(FRAME_S);
    assert!(rt.find(FLOATING_VIDEO_KEY).is_some());
    assert!(!tree(&rt).contains(PAUSED), "{}", tree(&rt));
}

#[test]
fn a_paused_talker_beside_a_picture_is_their_avatar() {
    let (mut rt, _inbox) = with_camera(true);
    open_hangout(&mut rt);
    let talking = || call_view(7, false, &[2, 3], &[2], &[3], &[], &[2]);
    post(&mut rt, talking());
    rt.update(|shell, tx| {
        shell.poll_call_videos(0.0, tx);
    });
    their_frame(&mut rt, 64, 36);
    poll_until_changed(&mut rt);
    click(&mut rt, &channel_key(&channel_id(1)));
    rt.frame(FRAME_S);
    let inset = format!("{FLOATING_VIDEO_KEY}-talker");
    let [_, _, width, height] = drawn(&rt, &inset);
    assert!(width > height * 1.5, "their camera: {width}×{height}");

    post_view(&mut rt, cameras_paused(talking(), &[2]));
    for _ in 0..60 {
        rt.frame(FRAME_S);
    }
    let [_, _, width, height] = drawn(&rt, &inset);
    assert!((width - height).abs() < 1.5, "avatar: {width}×{height}");
}

#[test]
fn the_viewer_showing_a_picture_alone_says_it_is_paused() {
    let mut rt = watching_their_camera();
    click(
        &mut rt,
        &format!("call-tile-{}-full-screen", Uuid::from_u128(2)),
    );
    rt.frame(FRAME_S);
    click(&mut rt, crate::call_viewer::VIEWER_LAYOUT_KEY);
    click(&mut rt, "call-layout-alone");
    assert!(!tree(&rt).contains(PAUSED));
    // The viewer covers the stage, so these are its own words.
    post_view(&mut rt, receiving(VideoKind::Camera, true));
    assert!(tree(&rt).contains(PAUSED), "{}", tree(&rt));
    post_view(&mut rt, reconnecting(receiving(VideoKind::Camera, true)));
    assert!(!tree(&rt).contains(PAUSED), "{}", tree(&rt));
    assert!(tree(&rt).contains("Reconnecting"), "{}", tree(&rt));
}

#[test]
fn the_floating_video_says_it_is_paused() {
    let mut rt = watching_their_camera();
    click(&mut rt, &channel_key(&channel_id(1)));
    rt.frame(FRAME_S);
    assert!(rt.find(FLOATING_VIDEO_KEY).is_some());
    assert!(!tree(&rt).contains(PAUSED));
    post_view(&mut rt, receiving(VideoKind::Camera, true));
    assert!(tree(&rt).contains(PAUSED), "{}", tree(&rt));
}
