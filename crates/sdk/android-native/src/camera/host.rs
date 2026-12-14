//! The Kotlin camera host (`com.papo.sdk.CallCamera`) as native code reaches it, both ways.
//!
//! Down: `papocamerasrc` asks it to open, start, stop and close the Camera2 device of a token,
//! from `GStreamer`'s threads (attached to the JVM once, for good). The host and its methods are
//! reached through the instance `NativeVideo` hands over on a Java thread, so no class is looked
//! up from a native thread, where the app's classes can't be found.
//!
//! Up: the host's camera thread hands each frame's planes (direct buffers, valid while the frame
//! is open), a mid-call failure, and a turn of the screen (a new camera selection) back through
//! the `CallCamera.native*` entry points.
//!
//! Owns the JVM's handle and the host's reference; what a token's frames do is `session.rs`'s.

use super::{
    frames::{Plane, Rotation, Yuv420},
    session,
};
use gstreamer as gst;
use jni::{
    JNIEnv, JavaVM,
    objects::{GlobalRef, JByteBuffer, JIntArray, JObject, JValue},
    sys::{jboolean, jint, jlong},
};
use std::{
    panic::{AssertUnwindSafe, catch_unwind},
    sync::OnceLock,
};

/// A camera opened by the host: the size it delivers and the turn that stands it upright.
pub(crate) struct Opened {
    pub(crate) width: usize,
    pub(crate) height: usize,
    pub(crate) rotation: Rotation,
}

/// Why a camera can't be had, as the engine tells them apart.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum OpenFailure {
    /// In use by another app, or too many cameras open.
    Busy,
    /// Missing, not allowed, disconnected, or failed.
    Unavailable,
}

impl OpenFailure {
    /// The error a source posts for it: busy is `GStreamer`'s resource-busy, the engine's
    /// `CameraFailure::Busy`; anything else reads as unavailable.
    pub(crate) fn message(self) -> gst::ErrorMessage {
        match self {
            Self::Busy => gst::error_msg!(gst::ResourceError::Busy, ["The camera is in use"]),
            Self::Unavailable => {
                gst::error_msg!(gst::ResourceError::OpenRead, ["The camera can't be opened"])
            }
        }
    }
}

/// The host's answers to `open`, the first of the four numbers it returns.
const OPENED: jint = 0;
const BUSY: jint = 1;

struct Host {
    vm: JavaVM,
    camera: GlobalRef,
}

static HOST: OnceLock<Host> = OnceLock::new();

/// Keeps the host `NativeVideo` hands over (one per process); false when it can't be kept.
pub(crate) fn install(env: &JNIEnv<'_>, camera: &JObject<'_>) -> bool {
    if HOST.get().is_some() {
        return true;
    }
    let (Ok(vm), Ok(camera)) = (env.get_java_vm(), env.new_global_ref(camera)) else {
        return false;
    };
    let _ = HOST.set(Host { vm, camera });
    true
}

/// Runs `work` on the host from this thread; `None` without a host, or when it threw.
fn call<T>(
    work: impl FnOnce(&mut JNIEnv<'_>, &JObject<'_>) -> jni::errors::Result<T>,
) -> Option<T> {
    let host = HOST.get()?;
    let mut env = host.vm.attach_current_thread_permanently().ok()?;
    let result = work(&mut env, host.camera.as_obj());
    if env.exception_check().unwrap_or(true) {
        let _ = env.exception_clear();
        return None;
    }
    result.ok()
}

fn token_value(token: u64) -> JValue<'static, 'static> {
    JValue::Long(i64::try_from(token).unwrap_or(i64::MAX))
}

/// Opens the front or back camera for `token`, waiting for the device (a few seconds at most).
pub(crate) fn open(token: u64, front: bool) -> Result<Opened, OpenFailure> {
    let answer = call(|env, camera| {
        let values = env
            .call_method(
                camera,
                "open",
                "(JZ)[I",
                &[token_value(token), JValue::Bool(jboolean::from(front))],
            )?
            .l()?;
        let values = JIntArray::from(values);
        let mut read = [0; 4];
        let copied = env.get_int_array_region(&values, 0, &mut read);
        // A native thread stays attached with no Java frame to free it: freed here.
        env.delete_local_ref(values)?;
        copied.map(|()| read)
    })
    .ok_or(OpenFailure::Unavailable)?;
    match answer {
        [OPENED, width, height, degrees] => {
            let side = |value: jint| {
                usize::try_from(value)
                    .ok()
                    .filter(|side| *side > 0 && side % 2 == 0)
            };
            match (side(width), side(height), Rotation::from_degrees(degrees)) {
                (Some(width), Some(height), Some(rotation)) => Ok(Opened {
                    width,
                    height,
                    rotation,
                }),
                _ => Err(OpenFailure::Unavailable),
            }
        }
        [BUSY, ..] => Err(OpenFailure::Busy),
        _ => Err(OpenFailure::Unavailable),
    }
}

/// Starts `token`'s frames; false when the capture can't start.
pub(crate) fn start(token: u64) -> bool {
    call(|env, camera| {
        env.call_method(camera, "start", "(J)Z", &[token_value(token)])?
            .z()
    })
    .unwrap_or(false)
}

/// Stops `token`'s frames; the device stays open.
pub(crate) fn stop(token: u64) {
    call(|env, camera| {
        env.call_method(camera, "stop", "(J)V", &[token_value(token)])
            .map(drop)
    });
}

/// Closes `token`'s device; when `wait`, until it is let go (a few seconds at most).
pub(crate) fn close(token: u64, wait: bool) {
    call(|env, camera| {
        env.call_method(
            camera,
            "close",
            "(JZ)V",
            &[token_value(token), JValue::Bool(jboolean::from(wait))],
        )
        .map(drop)
    });
}

/// The bytes of a direct buffer the host lends for the length of one call.
///
/// # Safety
/// `buffer` must stay valid and unchanged until the returned slice is dropped: the host closes
/// a frame's image only after `nativeFrame` returns.
pub(crate) unsafe fn lent<'a>(env: &JNIEnv<'_>, buffer: &JByteBuffer<'_>) -> Option<&'a [u8]> {
    let address = env.get_direct_buffer_address(buffer).ok()?;
    let length = env.get_direct_buffer_capacity(buffer).ok()?;
    if address.is_null() {
        return None;
    }
    // SAFETY: the address and capacity are the JVM's for a live direct buffer, kept by the
    // caller's contract for the slice's lifetime.
    Some(unsafe { std::slice::from_raw_parts(address, length) })
}

/// One frame of `token`'s camera: three `YUV_420_888` planes, `width` × `height`.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub extern "system" fn Java_com_papo_sdk_CallCamera_nativeFrame(
    env: JNIEnv<'_>,
    _: JObject<'_>,
    token: jlong,
    y: JByteBuffer<'_>,
    u: JByteBuffer<'_>,
    v: JByteBuffer<'_>,
    y_row_stride: jint,
    uv_row_stride: jint,
    uv_pixel_stride: jint,
    width: jint,
    height: jint,
) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let Some(open) = u64::try_from(token).ok().and_then(session::of) else {
            return;
        };
        let count = |value: jint| usize::try_from(value).ok();
        let (Some(y_row), Some(uv_row), Some(uv_pixel), Some(width), Some(height)) = (
            count(y_row_stride),
            count(uv_row_stride),
            count(uv_pixel_stride),
            count(width),
            count(height),
        ) else {
            return;
        };
        // SAFETY: the host keeps the frame's image open until this call returns, and the
        // slices don't outlive it.
        let planes = unsafe { (lent(&env, &y), lent(&env, &u), lent(&env, &v)) };
        let (Some(y), Some(u), Some(v)) = planes else {
            return;
        };
        let plane = |bytes, row_stride, pixel_stride| Plane {
            bytes,
            row_stride,
            pixel_stride,
        };
        open.push(&Yuv420 {
            width,
            height,
            y: plane(y, y_row, 1),
            u: plane(u, uv_row, uv_pixel),
            v: plane(v, uv_row, uv_pixel),
        });
    }));
}

/// `token`'s camera was lost mid-call: `busy` when another app took it.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_papo_sdk_CallCamera_nativeFailed(
    _: JNIEnv<'_>,
    _: JObject<'_>,
    token: jlong,
    busy: jboolean,
) {
    let _ = catch_unwind(|| {
        let Ok(token) = u64::try_from(token) else {
            return;
        };
        let failure = if busy == 0 {
            OpenFailure::Unavailable
        } else {
            OpenFailure::Busy
        };
        session::lost(token, failure);
    });
}

/// The screen turned: a camera open now is upright no more, so the choice of camera changed.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_papo_sdk_CallCamera_nativeTurned(_: JNIEnv<'_>, _: JObject<'_>) {
    super::turned();
}
