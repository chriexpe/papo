#!/usr/bin/env bash
# Provides GStreamer for the iOS Simulator and for iPhones, in target/ios-gstreamer/simulator and
# target/ios-gstreamer/iphone: the pinned package's static library for Apple silicon, and the pkg-config
# files that the Rust bindings ask for. Runs on macOS and, with LLVM installed, on Linux. Libraries that
# are already there are kept.
set -euo pipefail
cd "$(dirname "$0")/.."

version=1.28.10
sha256=2b6a37d8923712a549e029ed376438fc5bfd5a4ff929d365cc68c00ebdb59a36
url=https://gstreamer.freedesktop.org/data/pkg/ios/$version/gstreamer-$version-xcframework.tar.xz
out=$PWD/target/ios-gstreamer

# The package is over a gigabyte and holds every platform. Two slices stay, each for one processor.
download() {
    local package=$out/download/gstreamer.tar.xz
    local simulator=ios-arm64_x86_64-simulator iphone=ios-arm64
    mkdir -p "$out/download"
    bash scripts/ci-gstreamer-download.sh "$url" "$package" "$sha256"
    if tar --version | grep -q bsdtar; then
        tar -xJf "$package" -C "$out/download" --include "*/$simulator/*" --include "*/$iphone/*"
    else
        tar -xJf "$package" -C "$out/download" --wildcards "*/$simulator/*" "*/$iphone/*"
    fi
    rm "$package"
    keep_slice "$simulator" "$out/simulator"
    keep_slice "$iphone" "$out/iphone"
    rm -r "$out/download"
}

# Moves what a build needs of the slice named $1 to $2.
keep_slice() {
    local slice lipo
    slice=$(find "$out/download" -type d -name "$1")
    lipo=$(command -v lipo || command -v llvm-lipo || ls /usr/bin/llvm-lipo-* | tail -n1)
    mkdir -p "$2"
    cp "$slice/Headers/arm64/glibconfig.h" "$2/"
    if "$lipo" -archs "$slice/libGStreamer.a" | grep -q ' '; then
        "$lipo" "$slice/libGStreamer.a" -thin arm64 -output "$2/libGStreamer.a"
    else
        mv "$slice/libGStreamer.a" "$2/"
    fi
}

# GStreamer ships no pkg-config files for iOS, and the Rust bindings ask pkg-config for versions.
# These name no library: the app links the one static archive itself. $1 is the platform's folder.
write_pkg_config() {
    local glib_version module module_version
    glib_version=$(awk '/define GLIB_(MAJOR|MINOR|MICRO)_VERSION/ { printf "%s%s", dot, $3; dot = "." }' \
        "$1/glibconfig.h")
    mkdir -p "$1/pkgconfig"
    for module in glib-2.0 gobject-2.0 gio-2.0 \
        gstreamer-{,app-,audio-,base-,rtp-,sdp-,video-,webrtc-}1.0; do
        module_version=$version
        case $module in g[lio]*) module_version=$glib_version ;; esac
        printf 'Name: %s\nDescription: %s in the iOS archive\nVersion: %s\n' \
            "$module" "$module" "$module_version" >"$1/pkgconfig/$module.pc"
    done
}

[[ -f $out/simulator/libGStreamer.a && -f $out/iphone/libGStreamer.a ]] || download
write_pkg_config "$out/simulator"
write_pkg_config "$out/iphone"
ls -lh "$out"/*/libGStreamer.a
