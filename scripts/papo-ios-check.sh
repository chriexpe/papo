#!/usr/bin/env bash
# Check the iOS code on Linux: format, and build and test PapoKit against the real SDK and its
# loopback server. The app itself needs Apple's frameworks: scripts/papo-ios-app.sh builds it on a
# Mac. Swift runs in Docker, without a network.
set -euo pipefail
cd "$(dirname "$0")/.."

swift_image=${PAPO_SWIFT_IMAGE:-swift:6.2}
package=ios/PapoKit
out=target/ios-check
library=$out/lib/libpapo_ffi.so
bindings=$out/bindings

swift_run() {
    # Every test has a server and databases of its own, and they run side by side.
    docker run --rm --network none --ulimit nofile=65536:65536 \
        --user "$(id -u):$(id -g)" -e HOME=/tmp \
        -e LD_LIBRARY_PATH="/papo/$out/lib" -v "$PWD:/papo" -w /papo "$swift_image" "$@"
}

# Replaces a file only when it changes, so that Swift does not recompile 97,000 lines for nothing.
replace() {
    cmp -s "$1" "$2" || cp "$1" "$2"
}

# The sources of the bindings are generated, so a fresh checkout has no directory for them.
mkdir -p "$out/lib" "$out/swift" "$package/Sources/PapoFFI" "$package/Sources/papo_ffiFFI"
cargo build --locked -p papo-ffi --features bindgen,integration-proof
# A copy without debug information: Swift links it on every build.
if [[ target/debug/libpapo_ffi.so -nt $library ]]; then
    strip --strip-debug -o "$library" target/debug/libpapo_ffi.so
fi
scripts/papo-ios-bindings.sh target/debug/papo-sdk-bindgen "$library" "$bindings"
replace "$bindings/papo_ffi.swift" "$package/Sources/PapoFFI/papo_ffi.swift"
replace "$bindings/papo_ffiFFI.h" "$package/Sources/papo_ffiFFI/papo_ffiFFI.h"
replace "$bindings/papo_ffiFFI.modulemap" "$package/Sources/papo_ffiFFI/module.modulemap"

swift_run swift format lint --strict --recursive --configuration ios/.swift-format \
    "$package/Package.swift" "$package/Sources/PapoModel" "$package/Tests" \
    ios/app/Sources ios/app/Shared ios/app/Widgets ios/app/UITests
swift_run swift test --package-path "$package" --scratch-path "$out/swift" \
    -Xlinker "-L/papo/$out/lib" -Xlinker --allow-shlib-undefined "$@"
