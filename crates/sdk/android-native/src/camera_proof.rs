//! Opt-in Android instrumentation input for the call camera: runs `papocamerasrc` (the real
//! Camera2 host, the real source) through the elements papo-call's capture puts after a camera
//! (`camera_capture.rs`: a queue, conversion, scaling, rate) into an `appsink` for a while, and
//! reports what came through.
//! Linked only into the proof APK's image; no call, SDK or engine is involved, so what it shows
//! is the source itself: it opens, delivers upright frames at the size it declared, and lets the
//! device go when closed.

use gst::prelude::*;
use gstreamer as gst;
use gstreamer_app as gst_app;
use jni::{
    JNIEnv,
    objects::JClass,
    sys::{jboolean, jint, jintArray, jlong},
};
use std::{
    panic::catch_unwind,
    time::{Duration, Instant},
};

/// The first of the four numbers returned: how the run went.
const CAPTURED: jint = 0;
const BUSY: jint = 1;
const UNAVAILABLE: jint = 2;
const NOT_RUN: jint = 3;

/// What one run saw: `[status, frames, width, height]`.
fn capture(front: bool, run: Duration) -> [jint; 4] {
    if crate::INITIALIZED.get() != Some(&true) {
        return [NOT_RUN, 0, 0, 0];
    }
    let facing = if front { "front" } else { "back" };
    let Ok(source) = gst::ElementFactory::make("papocamerasrc")
        .property_from_str("facing", facing)
        .build()
    else {
        return [NOT_RUN, 0, 0, 0];
    };
    let sink = gst_app::AppSink::builder()
        .sync(false)
        .max_buffers(2)
        .drop(true)
        .build();
    let capture = ["queue", "videoconvert", "videoscale", "videorate"]
        .into_iter()
        .map(|name| gst::ElementFactory::make(name).build())
        .collect::<Result<Vec<_>, _>>();
    let Ok(capture) = capture else {
        return [NOT_RUN, 0, 0, 0];
    };
    let chain: Vec<&gst::Element> = std::iter::once(&source)
        .chain(capture.iter())
        .chain(std::iter::once(sink.upcast_ref()))
        .collect();
    let pipeline = gst::Pipeline::new();
    if pipeline.add_many(chain.iter().copied()).is_err()
        || gst::Element::link_many(chain.iter().copied()).is_err()
    {
        return [NOT_RUN, 0, 0, 0];
    }
    if pipeline.set_state(gst::State::Playing).is_err() {
        let status = failure(&pipeline);
        let _ = pipeline.set_state(gst::State::Null);
        return [status, 0, 0, 0];
    }
    let started = Instant::now();
    let (mut frames, mut width, mut height) = (0, 0, 0);
    while started.elapsed() < run {
        let Some(sample) = sink.try_pull_sample(gst::ClockTime::from_mseconds(200)) else {
            continue;
        };
        frames += 1;
        if let Some(fields) = sample.caps().and_then(|caps| caps.structure(0)) {
            width = fields.get::<i32>("width").unwrap_or(0);
            height = fields.get::<i32>("height").unwrap_or(0);
        }
    }
    let status = if frames > 0 {
        CAPTURED
    } else {
        failure(&pipeline)
    };
    // Closing waits for the device, so the next run can open it again.
    let _ = pipeline.set_state(gst::State::Null);
    [status, frames, width, height]
}

/// The error the source posted, as busy or unavailable.
fn failure(pipeline: &gst::Pipeline) -> jint {
    let busy = pipeline.bus().is_some_and(|bus| {
        bus.iter().any(|message| match message.view() {
            gst::MessageView::Error(error) => {
                error.error().kind::<gst::ResourceError>() == Some(gst::ResourceError::Busy)
            }
            _ => false,
        })
    });
    if busy { BUSY } else { UNAVAILABLE }
}

/// Runs the front or back camera for `millis` and returns `[status, frames, width, height]`.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_papo_sdk_NativeCameraProof_nativeCapture(
    env: JNIEnv<'_>,
    _: JClass<'_>,
    front: jboolean,
    millis: jlong,
) -> jintArray {
    let run = Duration::from_millis(u64::try_from(millis).unwrap_or(0));
    let seen = catch_unwind(|| capture(front != 0, run)).unwrap_or([NOT_RUN, 0, 0, 0]);
    let Ok(array) = env.new_int_array(4) else {
        return std::ptr::null_mut();
    };
    if env.set_int_array_region(&array, 0, &seen).is_err() {
        return std::ptr::null_mut();
    }
    array.into_raw()
}
