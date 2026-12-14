//! Final Android native image: generated `UniFFI` symbols, the SDK and `GStreamer` live together.
//! JNI handles are private adapter transport: each is a cloned generated handle consumed once.
//! No engine registry, independent SDK image, decoded frame array or domain JSON crosses JNI.
mod camera;
#[cfg(feature = "integration-proof")]
mod camera_proof;
mod destination;
mod devices;
mod export;
#[cfg(feature = "integration-proof")]
mod integration_proof;
mod logcat;
mod picture_size;
mod plugins;
mod screen;
mod surface;

use jni::{
    JNIEnv,
    objects::{JClass, JObject, JString},
    sys::{jboolean, jlong},
};
use papo_ffi::{FfiNativeServices, call_native::FfiVideoDestination, calls::FfiCall};
use papo_sdk::{VideoKind, VideoTarget};
use std::{
    panic::{AssertUnwindSafe, catch_unwind},
    sync::{Arc, OnceLock},
};
use uniffi::{FfiConverterArc, ffi::Handle};

// Required by UniFFI when a final cdylib links its component as an rlib. Metadata and every
// generated entrypoint come from the same linked component as the JNI handle conversions.
papo_ffi::uniffi_reexport_scaffolding!();
static INITIALIZED: OnceLock<bool> = OnceLock::new();

/// Registers this image's linked plugins and the call camera, and keeps the Kotlin camera host
/// `camera` (`com.papo.sdk.CallCamera`). The SDK factory opens devices only on demand.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_papo_sdk_NativeVideo_nativeInitialize(
    mut env: JNIEnv<'_>,
    _: JClass<'_>,
    camera: JObject<'_>,
) {
    logcat::install();
    let result = catch_unwind(AssertUnwindSafe(|| {
        *INITIALIZED.get_or_init(initialize_media) && camera::host::install(&env, &camera)
    }));
    if !matches!(result, Ok(true)) {
        let _ = env.throw_new(
            "java/lang/IllegalStateException",
            "native media tools unavailable",
        );
    }
}

/// Registers the linked plugins and this image's own call camera, once per process.
fn initialize_media() -> bool {
    let ready = plugins::initialize() && camera::register();
    if ready {
        log::info!("native media tools ready");
    } else {
        log::error!("native media tools unavailable");
    }
    ready
}

/// Desktop's `PAPO_DEV_LOOPBACK=1`, for Android: a debug build run after
/// `adb shell setprop debug.papo.dev_loopback 1` lets a server on plain-HTTP loopback (the SDK's
/// test server, through `adb reverse`) keep its Secure sign-in cookie. While it is set the SDK
/// connects only to loopback servers. Release builds never read the property.
fn dev_loopback() -> bool {
    cfg!(debug_assertions) && system_property("debug.papo.dev_loopback").as_deref() == Some("1")
}

#[cfg(target_os = "android")]
fn system_property(name: &str) -> Option<String> {
    let name = std::ffi::CString::new(name).ok()?;
    let mut value = [0 as libc::c_char; libc::PROP_VALUE_MAX as usize];
    // SAFETY: `name` is NUL-terminated and `value` has the PROP_VALUE_MAX bytes the call may write.
    unsafe { libc::__system_property_get(name.as_ptr(), value.as_mut_ptr()) };
    // SAFETY: the call always NUL-terminates `value`, also when the property is unset.
    let value = unsafe { std::ffi::CStr::from_ptr(value.as_ptr()) };
    value.to_str().ok().map(str::to_owned)
}

#[cfg(not(target_os = "android"))]
fn system_property(_name: &str) -> Option<String> {
    None
}

/// Returns a generated owned native-services handle from this exact final image.
/// The host initializes linked plugins before opening a client. The same image's `GStreamer`
/// is the SDK's media exporter (probe, copy and re-encode).
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_papo_sdk_NativeVideo_nativeServices(
    mut env: JNIEnv<'_>,
    _: JClass<'_>,
) -> jlong {
    let result = catch_unwind(|| {
        if !*INITIALIZED.get_or_init(initialize_media) {
            return Err("native media tools unavailable");
        }
        let factory = Arc::new(papo_call::GstreamerMediaFactory::new(
            Arc::new(devices::AndroidDevices),
            papo_call::ReceiveSlots::default(),
        ));
        let config = papo_sdk::ClientConfig {
            media_engine: Some(factory.clone()),
            voice_recorder: Some(factory),
            media_exporter: Some(Arc::new(export::GstExporter::default())),
            insecure_loopback: dev_loopback(),
            ..Default::default()
        };
        Ok(FfiNativeServices::from_sdk(config))
    });
    match result {
        Ok(Ok(services)) => {
            <FfiNativeServices as FfiConverterArc<papo_ffi::UniFfiTag>>::lower(services)
                .as_raw()
                .cast_signed()
        }
        Ok(Err(reason)) => {
            let _ = env.throw_new("java/lang/IllegalStateException", reason);
            0
        }
        Err(_) => {
            let _ = env.throw_new(
                "java/lang/IllegalStateException",
                "native services creation failed",
            );
            0
        }
    }
}

/// Consumes a generated `FfiCall` clone before any JNI conversion; the returned generated
/// destination clone is owned by Kotlin. Domain binding remains the typed `FfiCall` method.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_papo_sdk_NativeVideo_nativeCreateDestination(
    mut env: JNIEnv<'_>,
    _: JClass<'_>,
    call: jlong,
    surface: JObject<'_>,
    user: JString<'_>,
    screen: jboolean,
    sizes: JObject<'_>,
) -> jlong {
    // JNI's signed long carries the generated handle's complete unsigned bit pattern.
    if call == 0 || (call.cast_unsigned() & 1) != 0 {
        let _ = env.throw_new(
            "java/lang/IllegalArgumentException",
            "invalid native call capability",
        );
        return 0;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        // SAFETY contract is established by NativeVideo's private Kotlin method and the pinned
        // generated converter. No caller-generated numeric identity reaches this entrypoint.
        let handle = Handle::from_raw_unchecked(call.cast_unsigned());
        let call = <FfiCall as FfiConverterArc<papo_ffi::UniFfiTag>>::try_lift(handle)
            .map_err(|_| "invalid native call capability")?;
        let user: String = env
            .get_string(&user)
            .map_err(|_| "invalid native video target")?
            .into();
        let participant = user.parse().map_err(|_| "invalid native video target")?;
        let window =
            surface::Window::from_surface(&env, &surface).ok_or("native Surface unavailable")?;
        let target = VideoTarget {
            participant,
            kind: if screen == 0 {
                VideoKind::Camera
            } else {
                VideoKind::Screen
            },
        };
        let size = picture_size::PictureSize::of(&env, &sizes);
        destination::for_call(&call, target, window, size)
    }));
    match result {
        Ok(Ok(destination)) => lower_destination(destination),
        Ok(Err(reason)) => {
            let _ = env.throw_new("java/lang/IllegalStateException", reason);
            0
        }
        Err(_) => {
            let _ = env.throw_new(
                "java/lang/IllegalStateException",
                "native Surface creation failed",
            );
            0
        }
    }
}
/// A destination for Test camera's preview in `surface`, outside any call; the returned
/// generated destination clone is owned by Kotlin and handed to `FfiDeviceTests.testCamera`.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_papo_sdk_NativeVideo_nativeCreatePreviewDestination(
    mut env: JNIEnv<'_>,
    _: JClass<'_>,
    surface: JObject<'_>,
    sizes: JObject<'_>,
) -> jlong {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let window =
            surface::Window::from_surface(&env, &surface).ok_or("native Surface unavailable")?;
        let size = picture_size::PictureSize::of(&env, &sizes);
        destination::for_preview(window, size)
    }));
    match result {
        Ok(Ok(destination)) => lower_destination(destination),
        Ok(Err(reason)) => {
            let _ = env.throw_new("java/lang/IllegalStateException", reason);
            0
        }
        Err(_) => {
            let _ = env.throw_new(
                "java/lang/IllegalStateException",
                "native Surface creation failed",
            );
            0
        }
    }
}

fn lower_destination(destination: Arc<FfiVideoDestination>) -> jlong {
    <FfiVideoDestination as FfiConverterArc<papo_ffi::UniFfiTag>>::lower(destination)
        .as_raw()
        .cast_signed()
}
