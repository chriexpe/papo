// The C entry points of crates/sdk/ios-native. Everything else crosses through the generated
// UniFFI bindings (papo_ffiFFI.h).
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/// Starts GStreamer and registers the linked plugins, once per process.
/// False when an element that calls need is missing; stderr names it.
bool papo_ios_initialize(void);

/// An owned FfiNativeServices handle, to lift exactly once, or 0 when media is unavailable.
uint64_t papo_ios_native_services(void);

/// How many pictures a call receives at once.
uint8_t papo_ios_received_pictures(void);

/// The sound of calls goes another way than before, as after headphones were connected. Call it
/// before FfiCall.devicesChanged.
void papo_ios_sound_moved(void);

/// Stops the running call's speaker while iOS has the sound, or starts it again: iOS stops what plays
/// under it and never starts it by itself.
void papo_ios_hold_speaker(bool is_held);

/// What a picture of a call is: its size, and how its numbers mean colours.
typedef struct {
    /// Never 0.
    uint32_t width_px;
    uint32_t height_px;
    /// 601, 709 or 2020: the ITU-R recommendation whose matrix it has.
    uint32_t matrix;
    /// Whether black is 0 and white 255, and not 16 and 235.
    bool full_range;
} PapoPicture;

/// Memory for one picture: a plane of brightness, and one of colour pairs (Cb, Cr), half as high and
/// wide. The strides are the bytes from one row to the next.
typedef struct {
    uint8_t *luma;
    size_t luma_stride_bytes;
    uint8_t *chroma;
    size_t chroma_stride_bytes;
} PapoPlanes;

/// Where the pictures go. The functions are called with `context` on any thread, one at a time.
typedef struct {
    void *context;
    /// Fills in where to put a picture of this kind, with whole rows for it. False to go without it.
    bool (*prepare)(void *context, PapoPicture picture, PapoPlanes *planes);
    /// The picture is in the memory that `prepare` gave for it.
    void (*show)(void *context);
    /// The last call.
    void (*release)(void *context);
} PapoScreen;

/// An owned FfiVideoDestination handle, to lift exactly once, for what `user` shows in `call`: their
/// camera, or their screen. 0 when `user` is no UUID or the call is not to be had.
///
/// Takes over `call`, an owned FfiCall handle, and `screen`, which is released before the
/// destination's `release` returns, or before this returns 0.
uint64_t papo_ios_call_picture(uint64_t call, const char *user, bool is_screen, PapoScreen screen);

/// The same for a test of the camera outside of a call (FfiDeviceTests.testCamera).
uint64_t papo_ios_preview_picture(PapoScreen screen);

/// Who captures this iPhone's screen for a call.
typedef struct {
    void *context;
    /// Nobody holds the screen any more: the share stopped, the call is over, or it was never shared.
    /// Called once with `context`, on any thread. It must not wait.
    void (*released)(void *context);
} PapoScreenHost;

/// A screen for a call. Its frames go to `frames`, from papo_ios_push_screen, until papo_ios_end_screen.
typedef struct {
    /// An owned FfiScreenSource handle, to lift exactly once, or 0.
    uint64_t source;
    void *frames;
} PapoSharedScreen;

/// One frame of the screen, as it is in memory.
typedef struct {
    /// Its size, and with two planes how its numbers mean colours.
    PapoPicture picture;
    /// How many quarter turns to the right make it upright: 0 to 3.
    uint32_t quarter_turns;
    /// BGRA pixels, or only their brightness when there is a second plane.
    const uint8_t *pixels;
    size_t stride_bytes;
    /// Pairs of colours (Cb, Cr), half as high and wide, or NULL.
    const uint8_t *chroma;
    size_t chroma_stride_bytes;
} PapoScreenFrame;

/// A new screen, for FfiCall.startScreenShare.
PapoSharedScreen papo_ios_share_screen(PapoScreenHost host);

/// Copies one frame into the call. False when nothing takes it, as before the call does.
bool papo_ios_push_screen(const void *frames, PapoScreenFrame frame);

/// No more frames come. Once for each screen, after the last papo_ios_push_screen returned.
void papo_ios_end_screen(void *frames);

/// Runs the call engine on synthetic devices, blocking the thread for a minute at most.
/// 0 on success; 1 media unavailable, 2 not started, 3 no microphone, offer or ICE candidate,
/// 4 not released. Only in a library that holds the loopback server, as the app's tests have.
int32_t papo_ios_call_proof(void);

/// Answers the calls of a loopback server's voice channel, with a tone and pictures, until the
/// server shuts down. Takes over an owned FfiProductionProof handle. Only in such a library.
bool papo_ios_answer_calls(uint64_t proof);
