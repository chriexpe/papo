#!/usr/bin/env bash
# Builds the trial of the message list (ios/list-trial) and runs its measurements in the Simulator.
# Leaves a recording, the table of each moment, every measured frame and any crash report in
# target/ios-list-trial/result. Needs macOS, Xcode and XcodeGen; nothing is signed.
set -euo pipefail
cd "$(dirname "$0")/.."

out=$PWD/target/ios-list-trial
result=$out/result
rm -rf "$out"
mkdir -p "$result"

xcodebuild -version
xcodegen generate --spec ios/list-trial/project.yml --project "$out" --project-root ios/list-trial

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
project=(-project "$out/PapoListTrial.xcodeproj" -scheme PapoListTrial
    -destination "id=$device" -derivedDataPath "$out/build")
# Before the Simulator starts: on a small runner a build beside it takes many times longer.
xcodebuild build-for-testing "${project[@]}" -quiet

trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl bootstatus "$device" -b
xcrun simctl ui "$device" appearance light
# Without this, iOS can cover the first keyboard with a card about typing.
xcrun simctl spawn "$device" defaults write com.apple.keyboard.preferences \
    DidShowContinuousPathIntroduction -bool true

status=0
touch "$out/started"
xcrun simctl io "$device" recordVideo --codec h264 --force "$result/trial.mp4" &
recording=$!
xcodebuild test-without-building "${project[@]}" -resultBundlePath "$out/trial.xcresult" \
    -test-timeouts-enabled YES -maximum-test-execution-time-allowance 300 || status=1
# simctl writes the file's index only when it is interrupted.
kill -INT "$recording" || status=1
wait "$recording" || true

# What there is of these is wanted most after a failure, so none may keep the others from coming.
xcrun xcresulttool export attachments --path "$out/trial.xcresult" \
    --output-path "$result/tables" || status=1
frames=$(xcrun simctl get_app_container "$device" papo.list.trial data)/Documents || status=1
cp -R "$frames" "$result/frames" || status=1
mkdir -p "$result/crashes"
find "$HOME/Library/Logs/DiagnosticReports" -name 'PapoListTrial*' -newer "$out/started" \
    -exec cp {} "$result/crashes/" \; || true
exit "$status"
