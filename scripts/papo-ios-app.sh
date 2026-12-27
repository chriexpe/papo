#!/usr/bin/env bash
# Builds the iPhone app (ios/app) for the Simulator and runs its UI tests there, or packs it for
# iPhones. Needs macOS, Xcode, XcodeGen and Rust with the target aarch64-apple-ios-sim, or
# aarch64-apple-ios for the package.
#
# Usage: scripts/papo-ios-app.sh library|bindings|app|texts|iphone-library|package|test <light|dark> [half]
#   library  build the SDK with its calls, and the program that writes its Swift bindings; needs what
#            scripts/papo-ios-gstreamer.sh leaves
#   bindings write those bindings into PapoKit
#   app      generate the Xcode project, and build the app and its tests
#   texts    compare the texts of the app that was built with its string catalog
#   iphone-library  build the SDK for iPhones, without the tests' server, and the program that writes
#            its bindings
#   package  build the app for iPhones with that library, and leave target/ios-app/Papo.ipa. It is not
#            signed: whoever installs it signs it, as the stores for
#            sideloading do. With PAPO_GIPHY_API_KEY the app can search for GIFs. Leaves PapoKit with
#            bindings that the tests cannot use
#   test     run each class of tests in one look; leaves recordings, attachments, crash reports and
#            what the app spent its time on in target/ios-app/result. With a half, 0 or 1, it runs every
#            other class; the two halves change places with each GITHUB_RUN_NUMBER
set -euo pipefail
cd "$(dirname "$0")/.."

rust_target=aarch64-apple-ios-sim
minimum_ios=26.0
out=$PWD/target/ios-app
result=$out/result
library_dir=$PWD/target/$rust_target/debug
library=$library_dir/libpapo_sdk_ios.a
gstreamer=$PWD/target/ios-gstreamer/simulator
bindgen=target/debug/papo-sdk-bindgen
# The release version, which the settings show.
version=$(sed -n 's/^version = "\([^"]*\)"/\1/p' Cargo.toml | head -n1)

# The tests run the SDK's loopback server, so this library holds it; the app itself never starts it.
build_library() {
    IPHONEOS_DEPLOYMENT_TARGET=$minimum_ios \
        PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_LIBDIR=$gstreamer/pkgconfig \
        cargo rustc --locked -p papo-sdk-ios-native --features integration-proof --lib \
        --target "$rust_target" --crate-type staticlib
    ls -lh "$library"
    cargo build --locked -p papo-ffi --features bindgen --bin papo-sdk-bindgen
}

# The bindings of the library $1.
write_bindings() {
    local bindings=$out/bindings package=ios/PapoKit/Sources
    scripts/papo-ios-bindings.sh "$bindgen" "$1" "$bindings"
    # Generated, so a fresh checkout has neither.
    mkdir -p "$package/PapoFFI" "$package/papo_ffiFFI"
    cp "$bindings/papo_ffi.swift" "$package/PapoFFI/"
    cp "$bindings/papo_ffiFFI.h" "$package/papo_ffiFFI/"
    cp "$bindings/papo_ffiFFI.modulemap" "$package/papo_ffiFFI/module.modulemap"
}

# An iPhone of the newest installed iOS: the first one for the light look ($1), and one of another
# width for the dark look, because rows, titles and Apple's own controls change with it. Runtimes made
# for one device have a longer name and are left out, as is the folding iPhone: this design is for the
# usual shape.
find_iphone() {
    xcrun simctl list devices available --json | python3 -c '
import json, re, sys

def is_wide(device):
    return "Max" in device["name"]

runtimes = {}
for name, devices in json.load(sys.stdin)["devices"].items():
    version = re.search(r"SimRuntime\.iOS-(\d+)-(\d+)$", name)
    if version:
        runtimes[tuple(map(int, version.groups()))] = devices
for version in sorted(runtimes, reverse=True):
    phones = [
        device
        for device in runtimes[version]
        if device["name"].startswith("iPhone") and device["name"] != "iPhone Duo"
    ]
    if not phones:
        continue
    others = [phone for phone in phones if is_wide(phone) != is_wide(phones[0])]
    phone = (others or phones)[0] if sys.argv[1] == "dark" else phones[0]
    print("iOS", *version, phone["name"], file=sys.stderr)
    print(phone["udid"])
    sys.exit()
sys.exit("no iPhone Simulator is installed")' "$1"
}

project_arguments() {
    project=(-project ios/app/Papo.xcodeproj -scheme Papo -destination "id=$1"
        -derivedDataPath "$out/build" "PAPO_SDK_LIBRARY_DIR=$library_dir"
        "PAPO_GSTREAMER_DIR=$gstreamer" "MARKETING_VERSION=$version")
}

build_app() {
    xcodebuild -version
    xcodegen generate --spec ios/app/project.yml
    # Built for all Simulators alike.
    project_arguments "$(find_iphone light)"
    xcodebuild build-for-testing "${project[@]}" -quiet
    find "$out/build/Build/Products" -maxdepth 2 -name Papo.app -exec du -sh {} +
}

build_iphone_library() {
    local gstreamer=$PWD/target/ios-gstreamer/iphone
    # Its symbols say what the bindings are. Xcode strips the app.
    IPHONEOS_DEPLOYMENT_TARGET=$minimum_ios CARGO_PROFILE_RELEASE_STRIP=false \
        PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_LIBDIR=$gstreamer/pkgconfig \
        cargo rustc --locked --release -p papo-sdk-ios-native --lib \
        --target aarch64-apple-ios --crate-type staticlib
    cargo build --locked -p papo-ffi --features bindgen --bin papo-sdk-bindgen
}

package_app() {
    local gstreamer=$PWD/target/ios-gstreamer/iphone
    local library_dir=$PWD/target/aarch64-apple-ios/release archive=$out/Papo.xcarchive app
    write_bindings "$library_dir/libpapo_sdk_ios.a"
    if [[ -n ${PAPO_GIPHY_API_KEY:-} ]]; then
        printf 'PAPO_GIPHY_API_KEY = %s\n' "$PAPO_GIPHY_API_KEY" >ios/app/Private.xcconfig
    fi

    xcodebuild -version
    xcodegen generate --spec ios/app/project.yml
    rm -rf "$archive" "$out/package" "$out/Papo.ipa"
    xcodebuild archive -project ios/app/Papo.xcodeproj -scheme Papo -configuration Release \
        -destination generic/platform=iOS -derivedDataPath "$out/iphone-build" \
        -archivePath "$archive" "PAPO_SDK_LIBRARY_DIR=$library_dir" \
        "PAPO_GSTREAMER_DIR=$gstreamer" "MARKETING_VERSION=$version" \
        CODE_SIGNING_ALLOWED=NO -quiet
    app=$archive/Products/Applications/Papo.app
    check_package "$app/Papo"

    mkdir -p "$out/package/Payload"
    cp -R "$app" "$out/package/Payload/"
    (cd "$out/package" && zip -qry "$out/Papo.ipa" Payload)
    ls -lh "$out/Papo.ipa"
}

# What no compiler says and only an iPhone would: that the app $1 starts on the oldest iOS, which has no
# ScreenCaptureKit.
check_package() {
    local commands
    commands=$(otool -l "$1")
    if ! grep -q "minos $minimum_ios" <<<"$commands"; then
        echo "The app does not say that it runs on iOS $minimum_ios" >&2
        return 1
    fi
    if grep -B2 ScreenCaptureKit <<<"$commands" | grep -q 'cmd LC_LOAD_DYLIB'; then
        echo "The app needs ScreenCaptureKit to start" >&2
        return 1
    fi
}

# Waits for the app for as long as the file $2 is there: a test can fail before it opens the app. Then
# writes to $1 what every thread of it was doing until it was closed, looking a hundred times a second
# for at most five minutes. A screen that stands still shows here as one busy or waiting call.
sample_app() {
    local app
    while [[ -e $2 ]]; do
        if app=$(pgrep -x Papo); then
            sample "$app" 300 10 -mayDie -file "$1" >/dev/null
            return
        fi
        sleep 0.2
    done
}

# The first test after a Simulator's start can take longer than XCTest waits. This one only takes that
# time. When it fails, the tests after it say whether that matters.
warm_up() {
    xcodebuild test-without-building "${project[@]}" "-only-testing:PapoUITests/WarmUp" \
        -test-timeouts-enabled YES -maximum-test-execution-time-allowance 600 \
        >"$result/warm-up.txt" 2>&1 || echo "The first launch failed, see warm-up.txt"
}

# Runs the tests of one class ($3) on a device ($1) in one look ($2). They start from an app that has
# saved nothing yet: the server that another class signed in at is gone.
run_test_class() {
    local device=$1 look=$2 class=$3 recording sampling status=0
    local bundle=$out/$look-$class.xcresult testing=$out/testing
    xcrun simctl uninstall "$device" papo.app || true
    xcrun simctl io "$device" recordVideo --codec h264 --force "$result/$look-$class.mp4" &
    recording=$!
    touch "$testing"
    sample_app "$result/$look-$class.sample.txt" "$testing" &
    sampling=$!
    rm -rf "$bundle"
    xcodebuild test-without-building "${project[@]}" -resultBundlePath "$bundle" \
        "-only-testing:PapoUITests/$class" \
        -test-timeouts-enabled YES -default-test-execution-time-allowance 900 \
        -maximum-test-execution-time-allowance 900 || status=1
    rm -f "$testing"
    # simctl writes the file's index only when it is interrupted.
    kill -INT "$recording" || status=1
    wait "$recording" || true
    # It is sampled for as long as it runs, which can be longer than its test.
    xcrun simctl terminate "$device" papo.app || true
    wait "$sampling" || true
    # What there is of these is wanted most after a failure.
    xcrun xcresulttool export attachments --path "$bundle" \
        --output-path "$result/$look/$class" || status=1
    return "$status"
}

run_tests() {
    local look=$1 half=${2:-} number=0 device tests status=0
    device=$(find_iphone "$look")
    project_arguments "$device"
    rm -rf "$result"
    mkdir -p "$result/crashes" "$result/$look"
    # Expanded now: the trap runs after this function's variables are gone.
    trap "xcrun simctl shutdown $device || true" EXIT
    xcrun simctl bootstatus "$device" -b
    # Without this, iOS can cover the first keyboard with a card about typing.
    xcrun simctl spawn "$device" defaults write com.apple.keyboard.preferences \
        DidShowContinuousPathIntroduction -bool true
    xcrun simctl ui "$device" appearance "$look"
    warm_up
    touch "$out/started"
    for tests in ios/app/UITests/*Tests.swift; do
        number=$((number + 1))
        if [[ -n $half ]] && (((number + ${GITHUB_RUN_NUMBER:-0} + half) % 2)); then
            continue
        fi
        run_test_class "$device" "$look" "$(basename "$tests" .swift)" || status=1
    done
    # Of every process: the keyboard, for one, is not the app's own, and a test can fail on its end.
    find "$HOME/Library/Logs/DiagnosticReports" -name '*.ips' -newer "$out/started" \
        -exec cp {} "$result/crashes/" \; || true
    return "$status"
}

case "$*" in
library) build_library ;;
bindings) write_bindings "$library" ;;
app) build_app ;;
iphone-library) build_iphone_library ;;
package) package_app ;;
texts) python3 scripts/papo-ios-strings.py "$out/build" ios/app/Resources/Localizable.xcstrings ;;
"test light" | "test dark" | "test light "[01] | "test dark "[01]) run_tests "$2" "${3:-}" ;;
*)
    echo "usage: $0 library|bindings|app|texts|iphone-library|package|test <light|dark> [0|1]" >&2
    exit 2
    ;;
esac
