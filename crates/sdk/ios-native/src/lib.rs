//! Final iOS native image: generated `UniFFI` symbols, the SDK and `GStreamer` live together.
//! It registers the linked plugins and hands Swift the SDK's native services; everything else
//! crosses through the generated bindings. The C declarations are in
//! `ios/app/Native/papo_sdk_ios.h`.
#[cfg(feature = "integration-proof")]
mod answering_side;
#[cfg(feature = "integration-proof")]
mod call_proof;
mod devices;
mod picture;
mod plugins;
mod screen;

#[cfg(feature = "integration-proof")]
pub use answering_side::answer_calls;
#[cfg(feature = "integration-proof")]
pub use call_proof::papo_ios_call_proof;

use papo_call::ScreenFrames;
#[cfg(feature = "integration-proof")]
use papo_ffi::production_proof::{FfiProductionProof, FfiProofServer};
use papo_ffi::{
    FfiNativeServices,
    call_native::{FfiScreenSource, FfiVideoDestination},
    calls::FfiCall,
};
use papo_sdk::{VideoKind, VideoTarget};
use std::{
    ffi::{CStr, c_char, c_void},
    panic::{AssertUnwindSafe, catch_unwind},
    ptr,
    sync::{Arc, OnceLock},
};
use uniffi::{FfiConverterArc, Handle};

// Required by UniFFI when a final library links its component as an rlib. Metadata and every
// generated entrypoint come from the same linked component as the handle conversion below.
papo_ffi::uniffi_reexport_scaffolding!();

static INITIALIZED: OnceLock<bool> = OnceLock::new();

/// Registers this image's linked plugins, once per process. False when `GStreamer` can't start or
/// an element that calls need is missing.
#[unsafe(no_mangle)]
pub extern "C" fn papo_ios_initialize() -> bool {
    catch_unwind(|| *INITIALIZED.get_or_init(plugins::initialize)).unwrap_or(false)
}

/// Returns an owned `FfiNativeServices` handle, which the generated Swift converter lifts exactly
/// once, or 0 when the native media tools are unavailable. Devices open only on demand.
#[unsafe(no_mangle)]
pub extern "C" fn papo_ios_native_services() -> u64 {
    if !papo_ios_initialize() {
        return 0;
    }
    catch_unwind(|| {
        let factory = Arc::new(papo_call::GstreamerMediaFactory::new(
            Arc::new(devices::IosDevices),
            papo_call::ReceiveSlots::default(),
        ));
        let services = FfiNativeServices::from_sdk(papo_sdk::ClientConfig {
            media_engine: Some(factory.clone()),
            voice_recorder: Some(factory),
            media_exporter: Some(Arc::new(papo_media_export::GstExporter::default())),
            ..Default::default()
        });
        <FfiNativeServices as FfiConverterArc<papo_ffi::UniFfiTag>>::lower(services).as_raw()
    })
    .unwrap_or(0)
}

/// How many pictures a call receives at once.
#[unsafe(no_mangle)]
pub extern "C" fn papo_ios_received_pictures() -> u8 {
    papo_call::ReceiveSlots::default().video
}

/// The sound of calls goes another way than before, as after headphones were connected. Call it
/// before the call hears that its devices changed.
#[unsafe(no_mangle)]
pub extern "C" fn papo_ios_sound_moved() {
    devices::sound_moved();
}

/// Stops the running call's speaker while iOS has the sound, or starts it again.
#[unsafe(no_mangle)]
pub extern "C" fn papo_ios_hold_speaker(is_held: bool) {
    let _ = catch_unwind(|| devices::hold_speaker(is_held));
}

/// Returns an owned `FfiVideoDestination` handle, which the generated Swift converter lifts exactly
/// once, for the camera or the screen of `user` in `call`; 0 when `user` is no UUID. It takes over
/// `call`, an owned `FfiCall` handle from the generated converter, and `screen`, which is released
/// before the destination's release returns, or before this returns 0.
///
/// # Safety
/// `user` points to a C string, and the functions of `screen` may be called on any thread.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn papo_ios_call_picture(
    call: u64,
    user: *const c_char,
    is_screen: bool,
    screen: picture::Screen,
) -> u64 {
    catch_unwind(AssertUnwindSafe(|| {
        let handle = Handle::from_raw_unchecked(call);
        let call = <FfiCall as FfiConverterArc<papo_ffi::UniFfiTag>>::try_lift(handle).ok()?;
        // SAFETY: The caller's contract.
        let user = unsafe { CStr::from_ptr(user) };
        let target = VideoTarget {
            participant: user.to_str().ok()?.parse().ok()?,
            kind: if is_screen {
                VideoKind::Screen
            } else {
                VideoKind::Camera
            },
        };
        Some(lowered(picture::for_call(&call, target, screen)))
    }))
    .ok()
    .flatten()
    .unwrap_or(0)
}

/// Returns an owned `FfiVideoDestination` handle, as `papo_ios_call_picture` does, for a test of the
/// camera outside of a call.
#[unsafe(no_mangle)]
pub extern "C" fn papo_ios_preview_picture(screen: picture::Screen) -> u64 {
    catch_unwind(AssertUnwindSafe(|| lowered(picture::for_preview(screen)))).unwrap_or(0)
}

/// A screen that is to be shared, as [`papo_ios_share_screen`] gives it.
#[repr(C)]
pub struct SharedScreen {
    /// An owned `FfiScreenSource` handle, which the generated Swift converter lifts exactly once, or 0.
    pub source: u64,
    /// Where its frames go: for `papo_ios_push_screen`, until `papo_ios_end_screen`.
    pub frames: *mut c_void,
}

/// A new screen for a call, which `host` captures. `host` hears it once when nobody holds the screen
/// any more, also when it was never shared.
#[unsafe(no_mangle)]
pub extern "C" fn papo_ios_share_screen(host: screen::Host) -> SharedScreen {
    let shared = catch_unwind(AssertUnwindSafe(|| {
        let (source, frames) = screen::shared(host);
        SharedScreen {
            source: <FfiScreenSource as FfiConverterArc<papo_ffi::UniFfiTag>>::lower(source)
                .as_raw(),
            frames: Box::into_raw(Box::new(frames)).cast(),
        }
    }));
    shared.unwrap_or(SharedScreen {
        source: 0,
        frames: ptr::null_mut(),
    })
}

/// Hands one frame to the call that the screen of `frames` is shared in, and copies it. False when
/// nothing takes it: no call does yet or any more, or it can't be read.
///
/// # Safety
/// `frames` comes from [`papo_ios_share_screen`] and was not ended. Each plane of `frame` has whole
/// rows, and stays as it is until this returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn papo_ios_push_screen(frames: *const c_void, frame: screen::Frame) -> bool {
    if frames.is_null() {
        return false;
    }
    catch_unwind(AssertUnwindSafe(|| {
        // SAFETY: The caller's contract, for both.
        unsafe { screen::push(&*frames.cast::<ScreenFrames>(), &frame) }
    }))
    .unwrap_or(false)
}

/// No more frames come. The screen goes on showing its last one until the call lets go of it.
///
/// # Safety
/// `frames` comes from [`papo_ios_share_screen`], is ended once, and nobody uses it any more.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn papo_ios_end_screen(frames: *mut c_void) {
    if !frames.is_null() {
        // SAFETY: The caller's contract.
        let frames = unsafe { Box::from_raw(frames.cast::<ScreenFrames>()) };
        let _ = catch_unwind(AssertUnwindSafe(|| drop(frames)));
    }
}

fn lowered(destination: Arc<FfiVideoDestination>) -> u64 {
    <FfiVideoDestination as FfiConverterArc<papo_ffi::UniFfiTag>>::lower(destination).as_raw()
}

/// Has this image's media answer the calls of the proof's primary server until it shuts down.
/// `proof` is an owned `FfiProductionProof` handle from the generated Swift converter, which this
/// takes over; no other number may be passed. False when media is unavailable or the proof closed.
#[cfg(feature = "integration-proof")]
#[unsafe(no_mangle)]
pub extern "C" fn papo_ios_answer_calls(proof: u64) -> bool {
    catch_unwind(AssertUnwindSafe(|| {
        let handle = Handle::from_raw_unchecked(proof);
        let proof = <FfiProductionProof as FfiConverterArc<papo_ffi::UniFfiTag>>::try_lift(handle);
        papo_ios_initialize()
            && proof.is_ok_and(|proof| {
                proof
                    .answer_calls_with(FfiProofServer::Primary, answer_calls)
                    .is_ok()
            })
    }))
    .unwrap_or(false)
}
