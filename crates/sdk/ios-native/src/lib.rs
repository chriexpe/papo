//! Final iOS native image: generated `UniFFI` symbols, the SDK and `GStreamer` live together.
//! It registers the linked plugins and hands Swift the SDK's native services; everything else
//! crosses through the generated bindings. The C declarations are in
//! `ios/proof/Native/papo_sdk_ios.h`.
#[cfg(feature = "integration-proof")]
mod call_proof;
mod devices;
mod plugins;

#[cfg(feature = "integration-proof")]
pub use call_proof::papo_ios_call_proof;

use papo_ffi::FfiNativeServices;
use std::{
    panic::catch_unwind,
    sync::{Arc, OnceLock},
};
use uniffi::FfiConverterArc;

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
            ..Default::default()
        });
        <FfiNativeServices as FfiConverterArc<papo_ffi::UniFfiTag>>::lower(services).as_raw()
    })
    .unwrap_or(0)
}
