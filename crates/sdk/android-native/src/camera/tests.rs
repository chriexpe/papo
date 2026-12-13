//! The call camera without a phone: the element as the engine opens it, and a session pushing
//! upright frames, through `GStreamer` on the host.

use super::{
    frames::{Plane, Rotation, Yuv420},
    host::{OpenFailure, Opened},
    session::{self, Session},
};
use gst::prelude::*;
use gstreamer as gst;
use gstreamer_app as gst_app;

fn init() {
    gst::init().unwrap();
    assert!(super::register());
}

#[test]
fn without_a_camera_host_opening_fails_as_unavailable() {
    init();
    let source = gst::ElementFactory::make("papocamerasrc")
        .property_from_str("facing", "back")
        .build()
        .unwrap();
    assert_eq!(
        source.property::<Option<String>>("facing").as_deref(),
        Some("back")
    );
    assert!(
        source.static_pad("src").is_some(),
        "the engine reads the src pad's caps"
    );
    // As papo-call's `open_device` does: READY on a bus of its own, then the error it posted.
    let bus = gst::Bus::new();
    source.set_bus(Some(&bus));
    assert!(source.set_state(gst::State::Ready).is_err());
    let error = bus
        .iter()
        .find_map(|message| match message.view() {
            gst::MessageView::Error(error) => Some(error.error()),
            _ => None,
        })
        .unwrap();
    assert_eq!(
        error.kind::<gst::ResourceError>(),
        Some(gst::ResourceError::OpenRead)
    );
    let _ = source.set_state(gst::State::Null);
}

#[test]
fn busy_reads_as_resource_busy_for_the_engine() {
    init();
    // Posted as the source posts it, read as papo-call's `failure_of` reads it.
    let element = gst::ElementFactory::make("fakesrc").build().unwrap();
    let bus = gst::Bus::new();
    element.set_bus(Some(&bus));
    element.post_error_message(OpenFailure::Busy.message());
    let kind = bus.iter().find_map(|message| match message.view() {
        gst::MessageView::Error(error) => error.error().kind::<gst::ResourceError>(),
        _ => None,
    });
    assert_eq!(kind, Some(gst::ResourceError::Busy));
}

#[test]
fn a_session_pushes_its_frames_upright_and_a_closed_one_takes_none() {
    init();
    let appsrc = gst_app::AppSrc::builder()
        .format(gst::Format::Time)
        .caps(
            &gst::Caps::builder("video/x-raw")
                .field("format", "I420")
                .field("width", 2)
                .field("height", 4)
                .field("framerate", gst::Fraction::new(30, 1))
                .build(),
        )
        .build();
    let sink = gst_app::AppSink::builder().sync(false).build();
    let pipeline = gst::Pipeline::new();
    pipeline
        .add_many([appsrc.upcast_ref::<gst::Element>(), sink.upcast_ref()])
        .unwrap();
    appsrc.link(&sink).unwrap();
    pipeline.set_state(gst::State::Playing).unwrap();
    let token = session::next_token();
    let element: gst::Element = appsrc.clone().upcast();
    let open = Session::new(
        token,
        appsrc.clone(),
        element.downgrade(),
        &Opened {
            width: 4,
            height: 2,
            rotation: Rotation::Quarter,
        },
    );
    session::begin(&open);
    let luma = [0, 1, 2, 3, 10, 11, 12, 13];
    let (u, v) = ([100, 101], [200, 201]);
    let plane = |bytes, row_stride| Plane {
        bytes,
        row_stride,
        pixel_stride: 1,
    };
    let frame = Yuv420 {
        width: 4,
        height: 2,
        y: plane(&luma, 4),
        u: plane(&u, 2),
        v: plane(&v, 2),
    };
    session::of(token).unwrap().push(&frame);
    let sample = sink.pull_sample().unwrap();
    let buffer = sample.buffer().unwrap().map_readable().unwrap();
    assert_eq!(
        &buffer[..8],
        [10, 0, 11, 1, 12, 2, 13, 3],
        "turned a quarter, upright"
    );
    session::end(token);
    assert!(
        session::of(token).is_none(),
        "a late frame of a closed camera finds nothing"
    );
    pipeline.set_state(gst::State::Null).unwrap();
}

#[test]
fn the_engine_reads_the_opened_size_from_the_src_pad_before_anything_streams() {
    init();
    let source = gst::ElementFactory::make("papocamerasrc").build().unwrap();
    let bin = source.downcast_ref::<gst::Bin>().unwrap();
    // What opening sets: the upright caps on the bin's capsfilter.
    let shape = bin
        .children()
        .into_iter()
        .find(|child| {
            child
                .factory()
                .is_some_and(|factory| factory.name() == "capsfilter")
        })
        .unwrap();
    let opened = gst::Caps::builder("video/x-raw")
        .field("format", "I420")
        .field("width", 720)
        .field("height", 1280)
        .field("framerate", gst::Fraction::new(30, 1))
        .build();
    shape.set_property("caps", &opened);
    // As papo-call's `capture_size` asks, with nothing streamed yet.
    let answered = source.static_pad("src").unwrap().query_caps(None);
    let fields = answered.structure(0).unwrap();
    assert_eq!(fields.get::<i32>("width"), Ok(720));
    assert_eq!(fields.get::<i32>("height"), Ok(1280));
}
