#!/usr/bin/env bash
# Builds the iOS proof app (ios/proof) for the Simulator and runs it there. Needs macOS with
# Xcode; the app is not signed and never runs on an iPhone.
#
# Usage: scripts/papo-ios-proof.sh gstreamer|library|app|run
#   gstreamer  download the pinned package and keep the arm64 Simulator slice
#   library    build the SDK, papo-call and the UniFFI bindings
#   app        compile and link PapoProof.app
#   run        run it in a Simulator; writes proof.json, screen.png and stderr.txt to
#              target/ios/result and fails unless every step passed
set -euo pipefail
cd "$(dirname "$0")/.."

gst_version=1.28.10
gst_sha256=2b6a37d8923712a549e029ed376438fc5bfd5a4ff929d365cc68c00ebdb59a36
gst_url=https://gstreamer.freedesktop.org/data/pkg/ios/$gst_version/gstreamer-$gst_version-xcframework.tar.xz
rust_target=aarch64-apple-ios-sim
bundle_id=papo.proof.simulator
# The oldest iOS the proof is built for: its screen uses SwiftUI's NavigationStack.
minimum_ios=16.0

out=$PWD/target/ios
gst=$out/gstreamer
bindings=$out/bindings
library=$PWD/target/$rust_target/debug/libpapo_sdk_ios.a
app=$out/PapoProof.app
result=$out/result

provision_gstreamer() {
    mkdir -p "$out/download" "$gst"
    local package=$out/download/gstreamer.tar.xz
    bash scripts/ci-gstreamer-download.sh "$gst_url" "$package" "$gst_sha256"
    tar -xJf "$package" -C "$out/download" --include '*ios-arm64_x86_64-simulator/*'
    rm "$package"
    local slice
    slice=$(find "$out/download" -type d -name ios-arm64_x86_64-simulator)
    lipo "$slice/libGStreamer.a" -thin arm64 -output "$gst/libGStreamer.a"
    cp "$slice/Headers/arm64/glibconfig.h" "$gst/"
    rm -r "$out/download"
    ls -lh "$gst/libGStreamer.a"
}

# GStreamer ships no pkg-config files for iOS, and the Rust bindings ask pkg-config for versions.
# These name no library: the app links the one static archive itself.
write_pkg_config() {
    local glib_version module version
    glib_version=$(awk '/define GLIB_(MAJOR|MINOR|MICRO)_VERSION/ { printf "%s%s", dot, $3; dot = "." }' \
        "$gst/glibconfig.h")
    mkdir -p "$out/pkgconfig"
    for module in glib-2.0 gobject-2.0 gio-2.0 \
        gstreamer-{,app-,audio-,base-,rtp-,sdp-,video-,webrtc-}1.0; do
        version=$gst_version
        case $module in g[lio]*) version=$glib_version ;; esac
        printf 'Name: %s\nDescription: %s in the iOS archive\nVersion: %s\n' \
            "$module" "$module" "$version" >"$out/pkgconfig/$module.pc"
    done
}

build_library() {
    write_pkg_config
    IPHONEOS_DEPLOYMENT_TARGET=$minimum_ios \
        PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_LIBDIR=$out/pkgconfig \
        cargo rustc --locked -p papo-sdk-ios-native --features integration-proof \
        --target "$rust_target" --crate-type staticlib
    ls -lh "$library"
    cargo run --locked -p papo-ffi --features bindgen --bin papo-sdk-bindgen -- \
        generate "$library" --language swift --no-format --out-dir "$bindings"
    # UniFFI 0.32.2 declares this enum comparable, although the record boxed in it holds an
    # object and is not. Swift rejects that, so the declaration loses the claim.
    local claim='public enum FfiOperationOutcome: Equatable, Hashable {'
    grep -qxF "$claim" "$bindings/papo_ffi.swift"
    sed -i '' "s/^$claim\$/public enum FfiOperationOutcome {/" "$bindings/papo_ffi.swift"
}

build_app() {
    rm -rf "$app"
    mkdir -p "$app"
    cp ios/proof/Info.plist "$app/"
    local link=() name
    # AssetsLibrary is retired, but GStreamer's applemedia plugin still refers to it.
    for name in AssetsLibrary AudioToolbox AVFAudio AVFoundation CoreAudio CoreFoundation \
        CoreGraphics CoreMedia CoreVideo Foundation IOSurface Metal OpenGLES QuartzCore Security \
        SystemConfiguration UIKit VideoToolbox; do
        link+=(-framework "$name")
    done
    for name in bz2 c++ iconv resolv z; do
        link+=("-l$name")
    done
    xcrun --sdk iphonesimulator swiftc \
        -target "arm64-apple-ios$minimum_ios-simulator" \
        -swift-version 5 -parse-as-library -module-name PapoProof \
        -Xcc "-fmodule-map-file=$bindings/papo_ffiFFI.modulemap" \
        -Xcc "-fmodule-map-file=$PWD/ios/proof/Native/module.modulemap" \
        "$bindings/papo_ffi.swift" ios/proof/Sources/*.swift \
        "$library" "$gst/libGStreamer.a" "${link[@]}" \
        -o "$app/PapoProof"
    codesign --force --sign - "$app"
    ls -lh "$app/PapoProof"
}

# The first available iPhone of the newest installed iOS.
find_iphone() {
    xcrun simctl list devices available --json | python3 -c '
import json, sys

runtimes = json.load(sys.stdin)["devices"]
version = lambda name: [int(part) for part in name.rsplit("iOS-", 1)[1].split("-")]
for runtime in sorted((name for name in runtimes if "iOS-" in name), key=version, reverse=True):
    for device in runtimes[runtime]:
        if device["name"].startswith("iPhone"):
            print(device["udid"])
            sys.exit()
sys.exit("no iPhone Simulator is installed")'
}

run_app() {
    local device container deadline
    rm -rf "$result"
    mkdir -p "$result"
    device=$(find_iphone)
    # Expanded now: the trap runs after this function's variables are gone.
    trap "xcrun simctl shutdown $device || true" EXIT
    xcrun simctl bootstatus "$device" -b
    # An earlier run's result must not pass for this one's.
    xcrun simctl uninstall "$device" "$bundle_id" || true
    xcrun simctl install "$device" "$app"
    xcrun simctl launch --stderr="$result/stderr.txt" "$device" "$bundle_id"
    container=$(xcrun simctl get_app_container "$device" "$bundle_id" data)
    deadline=$((SECONDS + 240))
    until [ -f "$container/Documents/proof.json" ] || [ $SECONDS -ge $deadline ]; do
        sleep 1
    done
    xcrun simctl io "$device" screenshot "$result/screen.png" || echo "no screenshot" >&2
    cat "$result/stderr.txt" >&2 || true
    if [ ! -f "$container/Documents/proof.json" ]; then
        echo "The app gave no result in time; its crash reports, if any:" >&2
        find ~/Library/Logs/DiagnosticReports -name 'PapoProof*' -exec cp {} "$result/" \; -print >&2
        exit 1
    fi
    cp "$container/Documents/proof.json" "$result/"
    cat "$result/proof.json"
    python3 -c 'import json, sys; sys.exit(not json.load(open(sys.argv[1]))["passed"])' \
        "$result/proof.json"
}

case ${1:-} in
gstreamer) provision_gstreamer ;;
library) build_library ;;
app) build_app ;;
run) run_app ;;
*)
    echo "usage: $0 gstreamer|library|app|run" >&2
    exit 2
    ;;
esac
