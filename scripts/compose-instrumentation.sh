#!/usr/bin/env bash
# Run the app's actual instrumentation APK and reject empty or partial suites.
set -euo pipefail
cd "$(dirname "$0")/.."
adb install -r android/compose/build/outputs/apk/debug/compose-debug.apk
adb install -r android/compose/build/outputs/apk/androidTest/debug/compose-debug-androidTest.apk
tests=android/compose/src/androidTest/java
expected=$(grep -rhE '^[[:space:]]*@Test\b' "$tests" | wc -l)
test "$expected" -gt 0
report=android/compose/build/instrumentation.txt
adb shell am instrument -w -r -e class io.github.chriexpe.papo.compose.AllTests \
    io.github.chriexpe.papo.compose.test/androidx.test.runner.AndroidJUnitRunner | tee "$report"
grep -Eq "^OK \\($expected tests?\\)" "$report" || {
    echo "Expected $expected passing Compose instrumentation tests" >&2
    exit 1
}
