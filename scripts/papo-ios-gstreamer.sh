#!/usr/bin/env bash
# Provides GStreamer for the iOS Simulator in target/ios-gstreamer: the pinned package's static library
# for Apple silicon, and the pkg-config files that the Rust bindings ask for. Runs on macOS and, with
# LLVM installed, on Linux. A library that is already there is kept.
set -euo pipefail
cd "$(dirname "$0")/.."

version=1.28.10
sha256=2b6a37d8923712a549e029ed376438fc5bfd5a4ff929d365cc68c00ebdb59a36
url=https://gstreamer.freedesktop.org/data/pkg/ios/$version/gstreamer-$version-xcframework.tar.xz
out=$PWD/target/ios-gstreamer

# The package is over a gigabyte and holds every platform. One slice for one processor stays.
download() {
    local package=$out/download/gstreamer.tar.xz wanted='*ios-arm64_x86_64-simulator/*' slice lipo
    mkdir -p "$out/download"
    bash scripts/ci-gstreamer-download.sh "$url" "$package" "$sha256"
    if tar --version | grep -q bsdtar; then
        tar -xJf "$package" -C "$out/download" --include "$wanted"
    else
        tar -xJf "$package" -C "$out/download" --wildcards "$wanted"
    fi
    rm "$package"
    slice=$(find "$out/download" -type d -name ios-arm64_x86_64-simulator)
    lipo=$(command -v lipo || command -v llvm-lipo || ls /usr/bin/llvm-lipo-* | tail -n1)
    cp "$slice/Headers/arm64/glibconfig.h" "$out/"
    "$lipo" "$slice/libGStreamer.a" -thin arm64 -output "$out/libGStreamer.a"
    rm -r "$out/download"
}

# GStreamer ships no pkg-config files for iOS, and the Rust bindings ask pkg-config for versions.
# These name no library: the app links the one static archive itself.
write_pkg_config() {
    local glib_version module module_version
    glib_version=$(awk '/define GLIB_(MAJOR|MINOR|MICRO)_VERSION/ { printf "%s%s", dot, $3; dot = "." }' \
        "$out/glibconfig.h")
    mkdir -p "$out/pkgconfig"
    for module in glib-2.0 gobject-2.0 gio-2.0 \
        gstreamer-{,app-,audio-,base-,rtp-,sdp-,video-,webrtc-}1.0; do
        module_version=$version
        case $module in g[lio]*) module_version=$glib_version ;; esac
        printf 'Name: %s\nDescription: %s in the iOS archive\nVersion: %s\n' \
            "$module" "$module" "$module_version" >"$out/pkgconfig/$module.pc"
    done
}

[[ -f $out/libGStreamer.a ]] || download
write_pkg_config
ls -lh "$out/libGStreamer.a"
