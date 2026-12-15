//! Links the final SDK image with one selected `GStreamer` Android toolchain.
use std::{env, path::PathBuf};

/// The static `GStreamer` plugins linked into the image (`plugins.rs` registers them).
const PLUGINS: &[&str] = &[
    "app",
    "coreelements",
    "audioconvert",
    "audioresample",
    "audiomixer",
    "audiotestsrc",
    "level",
    "volume",
    // Echo cancellation and noise suppression on the call's microphone (papo-call's
    // `audio_processing.rs`), as on the desktop.
    "webrtcdsp",
    // Play a test sound's MP3 (papo-call's `test_sound.rs`).
    "mpg123",
    "opus",
    // Opus's own parser: a muxer takes Opus only parsed.
    "opusparse",
    "rtp",
    "rtpmanager",
    "webrtc",
    "nice",
    "dtls",
    "srtp",
    "vpx",
    "videoconvertscale",
    // papo-call's camera capture paces frames with `videorate`.
    "videorate",
    "typefindfunctions",
    "ogg",
    "opensles",
    // The media exporter: containers, parsers, FFmpeg's decoders, x264 and AAC.
    "isomp4",
    "matroska",
    "videoparsersbad",
    "audioparsers",
    "libav",
    "x264",
    "voaacenc",
];

/// The static libraries those plugins need, from the selected archive.
const ARCHIVES: &[&str] = &[
    "gstapp-1.0",
    "gstcodecparsers-1.0",
    "gstwebrtcnice-1.0",
    "gstwebrtc-1.0",
    "gstsctp-1.0",
    "gstnet-1.0",
    "gstsdp-1.0",
    "gstrtp-1.0",
    "gstpbutils-1.0",
    // The static Ogg plugin also registers its OGM parsers, which require RIFF caps.
    "gstriff-1.0",
    // webrtcdsp's own: GStreamer's bad audio base, and WebRTC's audio processing (abseil inside).
    "gstbadaudio-1.0",
    "webrtc-audio-processing-2",
    "mpg123",
    "gstaudio-1.0",
    "gsttag-1.0",
    "gstvideo-1.0",
    "gstallocators-1.0",
    "gstbase-1.0",
    "gstreamer-1.0",
    "gio-2.0",
    "gobject-2.0",
    "gthread-2.0",
    "gmodule-2.0",
    "glib-2.0",
    "nice",
    "ssl",
    "crypto",
    "srtp2",
    "opus",
    "ogg",
    "vpx",
    "orc-0.4",
    "avfilter",
    "avformat",
    "avcodec",
    "swscale",
    "swresample",
    "avutil",
    "x264",
    "vo-aacenc",
    "bz2",
    "intl",
    "ffi",
    "iconv",
    "pcre2-8",
];

/// The Android system libraries the image links against.
const SYSTEM_LIBRARIES: &[&str] = &[
    "android",
    "log",
    "dl",
    "z",
    "m",
    "atomic",
    "OpenSLES",
    "c++_shared",
];

fn main() {
    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("android") {
        return;
    }
    println!("cargo:rerun-if-env-changed=PAPO_GST_ABI_ROOT");
    println!("cargo:rerun-if-env-changed=PAPO_ANDROID_RELEASE_SHRINK");
    let lib =
        PathBuf::from(env::var_os("PAPO_GST_ABI_ROOT").expect("set PAPO_GST_ABI_ROOT")).join("lib");
    // Android rejects unresolved native imports at dlopen, not at APK packaging time.
    println!("cargo:rustc-link-arg=-Wl,--no-undefined");
    if env::var("PAPO_ANDROID_RELEASE_SHRINK").as_deref() == Ok("1") {
        let exports = PathBuf::from(env::var_os("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"))
            .join("exports.map");
        println!("cargo:rerun-if-changed={}", exports.display());
        println!("cargo:rustc-link-arg=-Wl,--gc-sections");
        println!("cargo:rustc-link-arg=-Wl,--icf=safe");
        println!("cargo:rustc-link-arg=-Wl,--exclude-libs,ALL");
        println!(
            "cargo:rustc-link-arg=-Wl,--version-script={}",
            exports.display()
        );
    }
    println!("cargo:rustc-link-arg=-Wl,--start-group");
    for plugin in PLUGINS {
        println!(
            "cargo:rustc-link-arg={}",
            lib.join(format!("gstreamer-1.0/libgst{plugin}.a"))
                .display()
        );
    }
    for archive in ARCHIVES {
        println!(
            "cargo:rustc-link-arg={}",
            lib.join(format!("lib{archive}.a")).display()
        );
    }
    println!("cargo:rerun-if-env-changed=PAPO_ANDROID_BUILTINS");
    let builtins =
        PathBuf::from(env::var_os("PAPO_ANDROID_BUILTINS").expect("set PAPO_ANDROID_BUILTINS"));
    println!("cargo:rustc-link-arg={}", builtins.display());
    println!("cargo:rustc-link-arg=-Wl,--end-group");
    for system in SYSTEM_LIBRARIES {
        println!("cargo:rustc-link-arg=-l{system}");
    }
}
