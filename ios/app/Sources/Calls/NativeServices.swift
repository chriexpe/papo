//! What calls run on: the SDK's native services, which come from the library that holds the SDK and
//! GStreamer together. Everything else about a call crosses through the SDK's bindings.

import PapoFFI
import PapoNative

extension FfiNativeServices {
    /// Starts GStreamer, which takes a moment and blocks. It opens no microphone and no camera.
    ///
    /// Nil when GStreamer cannot start. The app then opens without calls instead of not at all.
    nonisolated static func linked() -> FfiNativeServices? {
        let handle = papo_ios_native_services()
        return handle == 0 ? nil : try? FfiConverterTypeFfiNativeServices_lift(handle)
    }
}
