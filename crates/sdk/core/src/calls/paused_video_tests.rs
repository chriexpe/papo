//! A video the server stops sending because it doesn't fit the receiver's link: the call says so,
//! and the engine is left as it was, since the route and its picture's destination stay.

use super::{
    fake_media::FakeVideoDestination,
    media_port::{MediaCommand, VideoDestinationId, VideoSlotBinding},
    model::{VideoKind, VideoTarget},
    regression_tests::{
        VIDEO_TEST_CHANNEL, VIDEO_TEST_GENERATION, VIDEO_TEST_PARTICIPANT, VideoTestCall,
        deliver_video_routes, joined_video_receiver,
    },
};
use papo_api::gateway::VoiceVideoRoute;
use std::sync::Arc;

#[tokio::test(start_paused = true)]
async fn a_paused_video_says_so_and_keeps_its_slot_until_it_comes_back() {
    let VideoTestCall {
        calls,
        handle,
        media,
        rx: _rx,
    } = joined_video_receiver().await;
    let lease = media.latest_lease().unwrap();
    let rt = tokio::runtime::Handle::current();
    handle
        .set_video_interest(vec![VideoTarget {
            participant: VIDEO_TEST_PARTICIPANT,
            kind: VideoKind::Camera,
        }])
        .unwrap();
    let destination = Arc::new(FakeVideoDestination::new(VideoDestinationId::from_raw(1)));
    handle
        .bind_video(
            VIDEO_TEST_PARTICIPANT,
            VideoKind::Camera,
            destination.clone(),
        )
        .unwrap();

    for (revision, paused) in [(1, false), (2, true), (3, false)] {
        deliver_video_routes(
            &calls,
            VIDEO_TEST_GENERATION,
            VIDEO_TEST_CHANNEL,
            "p1",
            revision,
            vec![VoiceVideoRoute {
                track_id: "papo-video-0".into(),
                user_id: VIDEO_TEST_PARTICIPANT.to_string(),
                kind: "video".into(),
                rtp_route_id: Some(7),
                paused,
            }],
            &rt,
        );
        let bindings = handle.snapshot().video_bindings;
        assert_eq!(bindings.len(), 1);
        assert_eq!(bindings[0].paused, paused, "revision {revision}");
        assert_eq!(bindings[0].destination_id, Some(destination_id()));
        let slots = last_slot_plan(&lease.commands());
        assert_eq!(slots.len(), 1);
        assert_eq!(slots[0].fence.map(|fence| fence.assignment_id), Some(7));
        assert_eq!(
            slots[0].destination.as_ref().map(|bound| bound.id()),
            Some(destination_id())
        );
        assert!(!destination.is_revoked());
    }
}

fn destination_id() -> VideoDestinationId {
    VideoDestinationId::from_raw(1)
}

fn last_slot_plan(commands: &[MediaCommand]) -> Vec<VideoSlotBinding> {
    commands
        .iter()
        .rev()
        .find_map(|command| match command {
            MediaCommand::SetVideoSlotPlan { slots, .. } => Some(slots.clone()),
            _ => None,
        })
        .expect("a slot plan")
}
