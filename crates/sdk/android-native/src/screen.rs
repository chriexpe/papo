//! The phone's screen in calls: the Kotlin host (`com.papo.sdk.CallScreenCapture`) captures it
//! through `MediaProjection` and hands each frame here, and papo-call's frame-fed screen
//! (`HostScreen::frames`) carries it into the call as the SDK's `FfiScreenSource`.
//!
//! Down: once nobody holds the screen (the share stopped, the call ended, the source was never
//! used), the host is told to end its capture, from whatever thread let go, without waiting.
//! Up: the host's capture thread pushes each `RGBA_8888` frame (a direct buffer, valid while
//! the frame is open) through `CallScreenCapture.nativeFrame`.
//!
//! Owns the open screens by token. Consent, the projection, its virtual display and the
//! foreground service it needs are Kotlin's; converting, scaling and sending are papo-call's.

use jni::{
    JNIEnv, JavaVM,
    objects::{GlobalRef, JByteBuffer, JObject},
    sys::{jint, jlong},
};
use papo_call::{HostScreen, RgbaFrame, ScreenFrames};
use papo_ffi::call_native::FfiScreenSource;
use std::{
    collections::HashMap,
    panic::{AssertUnwindSafe, catch_unwind},
    sync::{Arc, LazyLock, Mutex, PoisonError},
};
use uniffi::FfiConverterArc;

/// The screens shared now, by the host's token: where a frame of each goes.
static SCREENS: LazyLock<Mutex<HashMap<u64, ScreenFrames>>> = LazyLock::new(Mutex::default);

fn screens() -> std::sync::MutexGuard<'static, HashMap<u64, ScreenFrames>> {
    SCREENS.lock().unwrap_or_else(PoisonError::into_inner)
}

/// The host to tell when its screen is let go of.
struct Host {
    vm: JavaVM,
    screen: GlobalRef,
}

impl Host {
    /// Tells the host its screen was let go of. The host only posts the work to its own thread,
    /// so this never waits on the capture. The thread stays attached, as the camera's do: the
    /// host's reference is dropped on it right after.
    fn released(&self) {
        let Ok(mut env) = self.vm.attach_current_thread_permanently() else {
            return;
        };
        let _ = env.call_method(self.screen.as_obj(), "released", "()V", &[]);
        if env.exception_check().unwrap_or(true) {
            let _ = env.exception_clear();
        }
    }
}

/// A new screen for the host `screen` under `token`, as a generated `FfiScreenSource` handle
/// Kotlin owns; frames pushed under `token` reach it from now on. 0 with an exception thrown
/// when it can't be made.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_papo_sdk_CallScreenCapture_nativeCreate(
    mut env: JNIEnv<'_>,
    screen: JObject<'_>,
    token: jlong,
) -> jlong {
    let made = catch_unwind(AssertUnwindSafe(|| {
        let token = u64::try_from(token).ok()?;
        let host = Host {
            vm: env.get_java_vm().ok()?,
            screen: env.new_global_ref(&screen).ok()?,
        };
        let (shared, frames) = HostScreen::frames(move || {
            screens().remove(&token);
            host.released();
        });
        screens().insert(token, frames);
        let source = FfiScreenSource::from_native(Arc::new(shared));
        Some(
            <FfiScreenSource as FfiConverterArc<papo_ffi::UniFfiTag>>::lower(source)
                .as_raw()
                .cast_signed(),
        )
    }));
    if let Ok(Some(handle)) = made {
        return handle;
    }
    let _ = env.throw_new(
        "java/lang/IllegalStateException",
        "screen source unavailable",
    );
    0
}

/// One frame of `token`'s screen: `width` × `height` RGBA pixels, rows `row_stride` bytes apart.
/// A frame of a screen already let go of is dropped.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_papo_sdk_CallScreenCapture_nativeFrame(
    env: JNIEnv<'_>,
    _: JObject<'_>,
    token: jlong,
    pixels: JByteBuffer<'_>,
    row_stride: jint,
    width: jint,
    height: jint,
) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let Some(frames) = u64::try_from(token)
            .ok()
            .and_then(|token| screens().get(&token).cloned())
        else {
            return;
        };
        let (Ok(width), Ok(height), Ok(bytes_per_row)) = (
            u32::try_from(width),
            u32::try_from(height),
            usize::try_from(row_stride),
        ) else {
            return;
        };
        // SAFETY: the host keeps the frame's image open until this call returns, and the slice
        // doesn't outlive it.
        let Some(pixels) = (unsafe { crate::camera::host::lent(&env, &pixels) }) else {
            return;
        };
        frames.push_rgba(RgbaFrame {
            width,
            height,
            bytes_per_row,
            pixels,
        });
    }));
}
