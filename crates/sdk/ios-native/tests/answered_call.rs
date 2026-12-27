//! A call of the real engine against the test's own answering side, on this host's `GStreamer` and
//! made-up devices: it connects, somebody is heard, their picture arrives, and the camera can be
//! turned on and a screen shared afterwards. A failure here is the engine's or the answering side's, not iOS's.

use gstreamer::{Buffer, Element, ElementFactory, prelude::*};
use papo_api::wire::{LoginRequest, RegisterRequest};
use papo_call::{
    CpuVideoDestination, GstreamerMediaFactory, HostScreen, MediaDevices, Nv12Planes, ReceiveSlots,
    VideoColour, VideoRotation,
};
use papo_sdk::{
    CallHandle, CallPhase, CallSettings, CallSnapshot, CaptureState, Client, ClientConfig,
    ConnectionState, DataRoot, LocalAudio, ScreenTransmission, Session, UnixMicros, Uuid,
    VideoDestinationId, VideoKind, VideoTarget, secret::test_store::ScriptedSecretStore,
};
use papo_test_server::{Config, TestServer};
use std::{
    error::Error,
    sync::{
        Arc,
        atomic::{AtomicBool, AtomicU16, Ordering},
    },
    time::Duration,
};

type Result<T = ()> = std::result::Result<T, Box<dyn Error>>;

const PATIENCE: Duration = Duration::from_secs(20);
const PASSWORD: &str = "Aabcdefghijklmnop!";
const OTHER: Uuid = Uuid::from_u128(777);

/// Tones and test pictures instead of devices. Remembers the loudest sample that was played.
#[derive(Default)]
struct MadeUpDevices {
    loudest: Arc<AtomicU16>,
}

impl MediaDevices for MadeUpDevices {
    fn microphone(&self) -> Option<Element> {
        let tone = ElementFactory::make("audiotestsrc").property("is-live", true);
        tone.build().ok()
    }

    fn speaker(&self) -> Option<Element> {
        let sink = ElementFactory::make("fakesink")
            .property("sync", true)
            .property("signal-handoffs", true)
            .build()
            .ok()?;
        let loudest = Arc::clone(&self.loudest);
        sink.connect("handoff", false, move |values| {
            let buffer = values.get(1)?.get::<Buffer>().ok()?;
            let samples = buffer.map_readable().ok()?;
            for sample in samples.as_chunks::<2>().0 {
                loudest.fetch_max(
                    i16::from_le_bytes(*sample).unsigned_abs(),
                    Ordering::Relaxed,
                );
            }
            None
        });
        Some(sink)
    }

    fn camera(&self, _: papo_sdk::CameraFacing) -> Option<Element> {
        let picture = ElementFactory::make("videotestsrc").property("is-live", true);
        picture.build().ok()
    }
}

#[test]
fn the_other_side_picks_up_is_heard_and_seen_and_takes_a_camera() -> Result {
    assert!(papo_sdk_ios::papo_ios_initialize());
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()?;
    let server = Arc::new(runtime.block_on(TestServer::start(Config::default()))?);
    let answering = runtime.spawn(papo_sdk_ios::answer_calls(Arc::clone(&server)));

    let devices = Arc::new(MadeUpDevices::default());
    let engine = GstreamerMediaFactory::new(
        Arc::clone(&devices) as Arc<dyn MediaDevices>,
        ReceiveSlots::default(),
    );
    let profile = tempfile::tempdir()?;
    let mut client = Client::open(
        DataRoot::new(profile.path()),
        Arc::new(ScriptedSecretStore::default()),
        ClientConfig {
            insecure_loopback: true,
            media_engine: Some(Arc::new(engine)),
            ..ClientConfig::default()
        },
    )?;
    client.block_on(call(&client, &server, &devices.loudest))??;
    client.shutdown()?;
    answering.abort();
    Ok(())
}

async fn call(client: &Client, server: &TestServer, loudest: &AtomicU16) -> Result {
    let session = sign_in(client, server).await?;
    let channel = server.create_voice_channel("table").await?.id.ok_or("id")?;
    server
        .seed_voice_occupant(&channel, &OTHER.to_string(), false, true, false)
        .await;
    let (channel_id, channel) = (channel.clone(), channel.parse()?);
    let mut resources = session.subscribe_resources();
    within(async {
        while resources
            .borrow_and_update()
            .channels
            .get(channel)
            .is_none()
        {
            resources.changed().await?;
        }
        Ok(())
    })
    .await?;

    let settings = CallSettings {
        audio: LocalAudio::Live,
        ..CallSettings::default()
    };
    let call = session.calls().join(channel, settings)?;
    until(&call, |now| now.phase == CallPhase::Connected).await?;
    within(async {
        while loudest.load(Ordering::Relaxed) < 500 {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        Ok(())
    })
    .await?;

    let target = VideoTarget {
        participant: OTHER,
        kind: VideoKind::Camera,
    };
    let screen = Arc::new(CpuVideoDestination::new(
        VideoDestinationId::from_raw(1),
        target,
    ));
    call.bind_video(OTHER, VideoKind::Camera, screen.clone())?;
    call.set_video_interest(vec![target])?;
    until_size(&screen, [320, 180]).await?;

    // Their screen gets the track that the camera leaves, and still looks like a screen.
    server
        .seed_voice_occupant(&channel_id, &OTHER.to_string(), false, true, true)
        .await;
    server
        .announce_voice_occupant(&channel_id, &OTHER.to_string())
        .await;
    let target = VideoTarget {
        participant: OTHER,
        kind: VideoKind::Screen,
    };
    let screen = Arc::new(CpuVideoDestination::new(
        VideoDestinationId::from_raw(2),
        target,
    ));
    until(&call, |now| {
        now.participants
            .iter()
            .any(|person| person.device.is_some_and(|device| device.screen_sharing))
    })
    .await?;
    call.bind_video(OTHER, VideoKind::Screen, screen.clone())?;
    call.set_video_interest(vec![target])?;
    until_size(&screen, [180, 320]).await?;

    call.set_camera(true)?;
    until(&call, |now| {
        now.camera_capture == CaptureState::Active && now.camera_transmission.is_some()
    })
    .await?;
    share_a_screen(&call).await?;
    assert_eq!(call.snapshot().phase, CallPhase::Connected);
    call.leave();
    Ok(())
}

/// A phone's screen that is held sideways and shows nothing new after its first frame.
async fn share_a_screen(call: &CallHandle) -> Result {
    let released = Arc::new(AtomicBool::new(false));
    let hears = Arc::clone(&released);
    let (screen, frames) = HostScreen::frames(move || hears.store(true, Ordering::Release));
    call.start_screen_share(Arc::new(screen))?;
    let (luma, chroma) = (vec![90; 64 * 32], vec![128; 64 * 16]);
    let frame = Nv12Planes {
        size_px: [60, 32],
        planes: [&luma, &chroma],
        strides: [64, 64],
        colour: VideoColour::from_caps_string("bt709"),
    };
    frames.push_nv12(&frame, VideoRotation::Right);
    until(call, |now| {
        now.screen_share == Some(ScreenTransmission::Sending)
    })
    .await?;
    assert!(!released.load(Ordering::Acquire));
    call.stop_screen_share()?;
    until(call, |now| now.screen_share.is_none()).await?;
    within(async {
        while !released.load(Ordering::Acquire) {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        Ok(())
    })
    .await
}

async fn sign_in(client: &Client, server: &TestServer) -> Result<Session> {
    let client = client.handle();
    let added = client.add_server(&server.base_url(), UnixMicros(0)).await?;
    let auth = client.auth(added.id)?;
    let (username, password) = ("caller".to_owned(), PASSWORD.to_owned());
    auth.register(RegisterRequest {
        username: username.clone(),
        password: password.clone(),
    })
    .await?;
    let session = auth
        .login(LoginRequest { username, password }, UnixMicros(0))
        .await?;
    let mut connection = session.subscribe_connection();
    while connection.borrow_and_update().state != ConnectionState::Online {
        connection.changed().await?;
    }
    Ok(session)
}

async fn until(call: &CallHandle, is_so: impl Fn(&CallSnapshot) -> bool) -> Result {
    let mut states = call.subscribe();
    within(async {
        while !is_so(&states.borrow_and_update()) {
            states.changed().await?;
        }
        Ok(())
    })
    .await
    .map_err(|error| format!("{error}, last seen: {:?}", call.snapshot()).into())
}

/// The frames of the size before may still be on their way.
async fn until_size(destination: &CpuVideoDestination, size_px: [u32; 2]) -> Result {
    within(async {
        loop {
            if destination
                .take()
                .is_some_and(|frame| frame.size_px() == size_px)
            {
                return Ok(());
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    })
    .await
}

async fn within(work: impl Future<Output = Result>) -> Result {
    tokio::time::timeout(PATIENCE, work).await?
}
