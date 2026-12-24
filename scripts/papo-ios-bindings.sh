#!/usr/bin/env bash
# Generate the Swift bindings from a built SDK library, and correct what UniFFI gets wrong.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# != 3 ]]; then
    echo 'usage: papo-ios-bindings.sh <bindgen> <library> <output-directory>' >&2
    exit 2
fi
bindgen=$1
library=$2
output=$3

mkdir -p "$output"
"$bindgen" generate "$library" --language swift --no-format --out-dir "$output"

# UniFFI 0.32.2 declares this enum comparable, although the record boxed in it holds an object and
# is not. Swift rejects that, so the declaration loses the claim.
claim='public enum FfiOperationOutcome: Equatable, Hashable {'
if ! grep -qxF "$claim" "$output/papo_ffi.swift"; then
    echo 'FfiOperationOutcome is no longer declared as expected: check whether it needs a fix' >&2
    exit 1
fi
sed -i.unfixed "s/^$claim\$/public enum FfiOperationOutcome {/" "$output/papo_ffi.swift"
rm "$output/papo_ffi.swift.unfixed"
