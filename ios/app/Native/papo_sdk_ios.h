// The C entry points of crates/sdk/ios-native. Everything else crosses through the generated
// UniFFI bindings (papo_ffiFFI.h).
#pragma once

#include <stdbool.h>
#include <stdint.h>

/// Starts GStreamer and registers the linked plugins, once per process.
/// False when an element that calls need is missing; stderr names it.
bool papo_ios_initialize(void);

/// An owned FfiNativeServices handle, to lift exactly once, or 0 when media is unavailable.
uint64_t papo_ios_native_services(void);

/// Runs the call engine on synthetic devices, blocking the thread for a minute at most.
/// 0 on success; 1 media unavailable, 2 not started, 3 no microphone, offer or ICE candidate,
/// 4 not released. Only in a library that holds the loopback server, as the app's tests have.
int32_t papo_ios_call_proof(void);
