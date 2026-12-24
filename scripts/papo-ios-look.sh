#!/usr/bin/env bash
# Builds the design demo (ios/look), walks through it in the Simulator in light and dark, and leaves
# a recording and pictures of each stop in target/ios-look/result. Needs macOS, Xcode and XcodeGen;
# nothing is signed.
set -euo pipefail
cd "$(dirname "$0")/.."

out=$PWD/target/ios-look
result=$out/result
rm -rf "$out"
mkdir -p "$result"

xcodebuild -version
xcodegen generate --spec ios/look/project.yml --project "$out" --project-root ios/look

# The first available iPhone of the newest installed iOS. Runtimes made for one device have a longer
# name and are left out, as is the folding iPhone: this design is for the usual shape.
device=$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys

runtimes = {}
for name, devices in json.load(sys.stdin)["devices"].items():
    version = re.search(r"SimRuntime\.iOS-(\d+)-(\d+)$", name)
    if version:
        runtimes[tuple(map(int, version.groups()))] = devices
for version in sorted(runtimes, reverse=True):
    for device in runtimes[version]:
        if device["name"].startswith("iPhone") and device["name"] != "iPhone Duo":
            print("iOS", *version, device["name"], file=sys.stderr)
            print(device["udid"])
            sys.exit()
sys.exit("no iPhone Simulator is installed")')
project=(-project "$out/PapoLook.xcodeproj" -scheme PapoLook -destination "id=$device"
    -derivedDataPath "$out/build")
# Before the Simulator starts: on a small runner a build beside it takes many times longer.
xcodebuild build-for-testing "${project[@]}" -quiet

trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl bootstatus "$device" -b
# Without this, iOS can cover the first keyboard with a card about typing.
xcrun simctl spawn "$device" defaults write com.apple.keyboard.preferences \
    DidShowContinuousPathIntroduction -bool true

status=0
for look in dark light; do
    xcrun simctl ui "$device" appearance "$look"
    xcrun simctl io "$device" recordVideo --codec h264 --force "$result/$look.mp4" &
    recording=$!
    xcodebuild test-without-building "${project[@]}" -resultBundlePath "$out/$look.xcresult" \
        -test-timeouts-enabled YES -maximum-test-execution-time-allowance 600 || status=1
    # simctl writes the file's index only when it is interrupted.
    kill -INT "$recording"
    wait "$recording" || true
    xcrun xcresulttool export attachments --path "$out/$look.xcresult" --output-path "$result/$look"
done
exit "$status"
