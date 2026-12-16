#!/usr/bin/env bash
# Builds the desktop client for macOS on a Mac: one universal `Papo.app` (Apple Silicon and
# Intel) with GStreamer inside, signed ad hoc, in a disk image.
#
# GStreamer is the official universal framework from gstreamer.freedesktop.org, at the version
# and checksums pinned below. The app carries only the plugins Papo uses (`plugins` below), in
# `Contents/PlugIns/GStreamer`, the libraries they and Papo load, in
# `Contents/Frameworks/GStreamer`, and the plugin scanner, in `Contents/Helpers`. The app points
# GStreamer there at startup (`gstreamer_bundle`), so nothing outside the app is read. The script
# then checks the result:
#   - both architectures are in the binary;
#   - no file in the app points outside it (a Homebrew or `/Library/Frameworks` path);
#   - the signature holds;
#   - with the installed framework moved away, every GStreamer element Papo makes loads from the
#     app's own plugins.
#
# Usage: scripts/papo-desktop-macos.sh [--install-gstreamer]
#   --install-gstreamer  download the pinned framework (runtime and development), check its
#                        checksums and install it with `installer` (needs sudo); without it, the
#                        framework must already be in /Library/Frameworks
# Needs Rust 1.99.1 with the aarch64-apple-darwin and x86_64-apple-darwin targets. Set
# PAPO_GIPHY_API_KEY to build with GIF search, and PAPO_UPDATES_FROM=github for the build the
# release attaches (it checks GitHub for updates). Writes
# target/macos/Papo-<version>-macos-universal.dmg and its .sha256.

set -euo pipefail

app_id=io.github.chriexpe.Papo
gstreamer_version=1.28.10
gstreamer_runtime_sha256=aefcfc170d13fdefc88823bfd0705da5e6cf7d9e99fd4c6f97145777aa3a67b9
gstreamer_devel_sha256=1ba986f922cf2c939b4cf43492f683cb787c4aa8ef52b43b6239c6f6dc5c6a40
framework=/Library/Frameworks/GStreamer.framework/Versions/1.0
targets=(aarch64-apple-darwin x86_64-apple-darwin)

# The plugins Papo's GStreamer pipelines use (calls, voice, the media players, attachments'
# decoding), as library names under the framework's lib/gstreamer-1.0.
plugins=(
    coreelements playback typefindfunctions app audioconvert audioresample audiomixer volume
    level videoconvertscale videorate videotestsrc audiotestsrc opus vpx rtp rtpmanager webrtc
    nice dtls srtp webrtcdsp rsrtp applemedia osxaudio isomp4 matroska ogg vorbis flac
    audioparsers mpg123 libav jpeg png videoparsersbad autodetect id3demux wavparse
    audiobuffersplit debugutilsbad
)
# Every element Papo makes, and what decodebin needs for attachments: each must load from the
# app's own plugins.
elements=(
    appsink appsrc audiobuffersplit audioconvert audiomixer audioresample audiotestsrc capsfilter
    decodebin fakesink fakesrc h264parse identity level mpegaudioparse nicesrc opusdec opusenc
    queue rtpbin rtpgccbwe rtph264depay rtph264pay rtphdrextclientaudiolevel rtpjitterbuffer
    rtpopusdepay rtpopuspay rtpvp8depay rtpvp8pay tee videoconvert videorate videoscale
    videotestsrc volume vp8dec vp8enc webrtcbin webrtcdsp webrtcechoprobe
    osxaudiosink osxaudiosrc avfvideosrc vtdec vtenc_h264
    qtdemux matroskademux oggdemux vorbisdec flacparse wavparse mpg123audiodec avdec_h264
    jpegdec pngdec
)

provision_only=false
install_gstreamer=false
while [ $# -gt 0 ]; do
    case "$1" in
        --provision-only) install_gstreamer=true; provision_only=true ;;
        --install-gstreamer) install_gstreamer=true ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/target/macos"
cd "$root"
mkdir -p "$out"

version="$(sed -n 's/^version = "\([^"]*\)"/\1/p' Cargo.toml | head -n1)"
[ -n "$version" ] || { echo "no version in Cargo.toml" >&2; exit 1; }

if $install_gstreamer; then
    downloads="$out/downloads"
    mkdir -p "$downloads"
    base="https://gstreamer.freedesktop.org/data/pkg/osx/$gstreamer_version"
    for kind in runtime devel; do
        if [ "$kind" = runtime ]; then
            pkg="gstreamer-1.0-$gstreamer_version-universal.pkg"
            sum="$gstreamer_runtime_sha256"
        else
            pkg="gstreamer-1.0-devel-$gstreamer_version-universal.pkg"
            sum="$gstreamer_devel_sha256"
        fi
        [ -f "$downloads/$pkg" ] || curl -fsSL --retry 3 -o "$downloads/$pkg" "$base/$pkg"
        echo "$sum  $downloads/$pkg" | shasum -a 256 -c -
        sudo installer -pkg "$downloads/$pkg" -target /
    done
fi
[ -d "$framework/lib/gstreamer-1.0" ] || { echo "GStreamer's framework is not installed" >&2; exit 1; }

if $install_gstreamer; then
    [ "$(PKG_CONFIG_PATH="$framework/lib/pkgconfig" pkg-config --modversion gstreamer-1.0)" = "$gstreamer_version" ]
fi
if $provision_only; then exit 0; fi

# Build each architecture against the framework, then join them.
export PKG_CONFIG_PATH="$framework/lib/pkgconfig"
# The framework's libraries hold both architectures, so its pkg-config serves the Intel build too.
export PKG_CONFIG_ALLOW_CROSS=1
export MACOSX_DEPLOYMENT_TARGET=14.0
# Room in the binary's header for the paths `papo-desktop-macos-libs.py` writes into it.
export RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }-C link-arg=-Wl,-headerpad_max_install_names"
for target in "${targets[@]}"; do
    cargo build --release --locked -p papo-desktop --target "$target"
done
staging="$out/staging"
rm -rf "$staging"
app="$staging/Papo.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Library/LaunchAgents"
lipo -create -output "$contents/MacOS/papo-desktop" \
    "target/${targets[0]}/release/papo-desktop" "target/${targets[1]}/release/papo-desktop"

# The bundle's description, its icon and the login item (`autostart::login_item`).
sed "s/@VERSION@/$version/g" packaging/macos/Info.plist > "$contents/Info.plist"
plutil -lint "$contents/Info.plist"
cp "packaging/macos/$app_id.LoginItem.plist" "$contents/Library/LaunchAgents/"
cp -R packaging/macos/pt-BR.lproj "$contents/Resources/"
cp -R crates/papo-call/notices/licenses "$contents/Resources/"
iconset="$out/Papo.iconset"
rm -rf "$iconset"
mkdir -p "$iconset"
for side in 16 32 128 256 512; do
    sips -z "$side" "$side" assets/icon-source.png --out "$iconset/icon_${side}x${side}.png" >/dev/null
    double=$((side * 2))
    sips -z "$double" "$double" assets/icon-source.png --out "$iconset/icon_${side}x${side}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$contents/Resources/Papo.icns"

# GStreamer: the plugins above and every library they and Papo load, pointing at each other.
python3 scripts/papo-desktop-macos-libs.py bundle "$framework" "$contents" "${plugins[@]}"

# Signed ad hoc from the inside out: every library and helper, then the app.
find "$contents/Frameworks" "$contents/PlugIns" "$contents/Helpers" -type f -print0 \
    | xargs -0 codesign --force --sign - --timestamp=none
codesign --force --sign - --timestamp=none "$contents/MacOS/papo-desktop"
codesign --force --sign - --timestamp=none "$app"

# The checks.
archs="$(lipo -archs "$contents/MacOS/papo-desktop")"
for arch in arm64 x86_64; do
    [[ " $archs " == *" $arch "* ]] || { echo "the binary lacks $arch ($archs)" >&2; exit 1; }
done
python3 scripts/papo-desktop-macos-libs.py check "$contents"
codesign --verify --deep --strict --verbose=2 "$app"
# The installed framework moved away, so nothing can load from it: GStreamer, as the app carries
# it and set up as the app sets it up (`gstreamer_bundle`), finds every element. gst-inspect runs
# from a copy of the app's GStreamer parts, outside the app, for the check only.
inspect="$out/inspect/Contents"
rm -rf "$out/inspect"
mkdir -p "$inspect/Frameworks" "$inspect/PlugIns"
cp -R "$contents/Frameworks/GStreamer" "$inspect/Frameworks/"
cp -R "$contents/PlugIns/GStreamer" "$inspect/PlugIns/"
cp -R "$contents/Helpers" "$inspect/"
python3 scripts/papo-desktop-macos-libs.py inspector "$framework" "$inspect"
sudo mv /Library/Frameworks/GStreamer.framework /Library/Frameworks/GStreamer.framework.away
restore() {
    sudo mv /Library/Frameworks/GStreamer.framework.away /Library/Frameworks/GStreamer.framework
}
trap restore EXIT
registry="$(mktemp -d)"
missing=()
for element in "${elements[@]}"; do
    if ! env -i HOME="$HOME" PATH=/usr/bin:/bin GST_REGISTRY_1_0="$registry/registry.bin" \
        GST_PLUGIN_SYSTEM_PATH_1_0="$inspect/PlugIns/GStreamer" \
        GST_PLUGIN_SCANNER_1_0="$inspect/Helpers/gst-plugin-scanner" \
        "$inspect/MacOS/gst-inspect-1.0" --exists "$element"; then
        missing+=("$element")
    fi
done
[ ${#missing[@]} -eq 0 ] || { echo "elements the app's GStreamer lacks: ${missing[*]}" >&2; exit 1; }
# The binary itself starts against the app's libraries (a missing one stops it in dyld at once).
log="$out/first-start.log"
"$contents/MacOS/papo-desktop" > "$log" 2>&1 &
started=$!
sleep 10
if ! kill -0 "$started" 2>/dev/null; then
    echo "papo-desktop stopped within 10 s of starting:" >&2
    tail -n 40 "$log" >&2
    exit 1
fi
kill "$started"
wait "$started" 2>/dev/null || true
restore
trap - EXIT

# The disk image: the app beside a link to Applications, to drag it into.
dmg="$out/Papo-$version-macos-universal.dmg"
ln -s /Applications "$staging/Applications"
rm -f "$dmg"
hdiutil create -volname Papo -srcfolder "$staging" -ov -format UDZO "$dmg"
(cd "$out" && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
echo "$dmg"
