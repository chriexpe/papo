#!/usr/bin/env bash
# Check the finished app with the Platform's loader and plugin search path.
# The SDK can provide different plugins and can mask missing dependencies.
set -euo pipefail
flatpak build --runtime --readonly --env=LC_ALL=C "${1:-target/flatpak/build}" sh -ec '
    # Papo opens WPE on demand, so checking the main executable alone misses it.
    for binary in /app/bin/papo-desktop /app/lib/libWPEWebKit-2.0.so.1 \
                  /app/libexec/wpe-webkit-2.0/WPE*Process; do
        libraries=$(ldd "$binary")
        if printf "%s\n" "$libraries" | grep "not found"; then
            echo "Missing runtime dependency for $binary" >&2
            exit 1
        fi
    done

    for element in qtdemux h264parse; do
        # Loading a plugin can fail even if its registry entry exists.
        details=$(gst-inspect-1.0 "$element")
        echo "$element"
        printf "%s\n" "$details" | grep -E "Filename|Version"
        if ! gst-inspect-1.0 --exists --atleast-version=1.28.10 "$element"; then
            echo "$element needs GStreamer 1.28.10 or newer" >&2
            exit 1
        fi
    done
'
