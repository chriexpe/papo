#!/usr/bin/env bash
# Fetch a pinned GStreamer package. Interrupted transfers stay outside the
# install path, and only a complete file matching the pin is reused.
set -euo pipefail
url=${1:?package URL required}
output=${2:?output file required}
expected=${3:?SHA-256 required}

verify_package() {
    printf '%s  %s\n' "$expected" "$1" | shasum -a 256 -c -
}

if [ -f "$output" ] && verify_package "$output"; then
    exit 0
fi

# The CDN can reset HTTP/2 streams mid-package. Ask for the remaining
# bytes on each retry, checking the entire result before installation.
partial=$(mktemp "$output.part.XXXXXXXX")
trap 'rm -f "$partial"' EXIT
for delay in 0 2 4 8 16 32; do
    sleep "$delay"
    # A failed segment can stick to one CDN cache entry. Retry the same
    # official path with a cache key scoped to this exact package.
    request=$url
    if [ "$delay" -ge 4 ]; then
        request="$url?sha256=$expected"
    fi
    if curl --http1.1 --fail --silent --show-error --location --continue-at - \
        --proto '=https' --proto-redir '=https' --connect-timeout 20 --max-time 1200 \
        --speed-limit 1024 --speed-time 60 --output "$partial" "$request"; then
        verify_package "$partial"
        mv -f "$partial" "$output"
        exit 0
    elif [ "$?" -eq 33 ]; then
        # A server without range support needs a fresh request.
        : > "$partial"
    fi
done
echo "Could not download $(basename "$output")" >&2
exit 1
