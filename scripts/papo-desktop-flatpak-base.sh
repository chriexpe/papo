#!/usr/bin/env bash
# Produce the WPE BaseApp bundle for GHCR or a local source build. No Papo source
# or release credentials are inputs to this build.
set -euo pipefail
cd "$(dirname "$0")/.."

id=io.github.chriexpe.Papo.BaseApp
manifest=packaging/flatpak/$id.yml
if [[ ${1:-} == --source-hash ]]; then
    sha256sum "$manifest" scripts/papo-desktop-flatpak-base.sh | sha256sum | cut -d' ' -f1
    exit
fi
branch=$(awk -F"'" '/^branch:/ {print $2}' "$manifest")
test -n "$branch"
out="$PWD/target/flatpak-base"
mkdir -p "$out"
flatpak-builder --user --force-clean --install-deps-from=flathub \
    --jobs="${PAPO_FLATPAK_JOBS:-4}" --state-dir="$out/state" --repo="$out/repo" \
    "$out/build" "$manifest"

files="$out/build/files"
if [[ ! -s "$files/lib/libWPEWebKit-2.0.so.1" ]]; then
    echo "BaseApp is missing /app/lib/libWPEWebKit-2.0.so.1" >&2
    exit 1
fi
for process in WPEWebProcess WPENetworkProcess WPEGPUProcess; do
    if [[ ! -x "$files/libexec/wpe-webkit-2.0/$process" ]]; then
        echo "BaseApp is missing executable $process" >&2
        exit 1
    fi
done
if [[ -e "$files/ruby/bin/ruby" ]]; then
    echo "BaseApp still contains the Ruby build tool" >&2
    exit 1
fi

# Check the exported development files after cleanup. Papo loads WPE at runtime,
# so its own build would miss broken include paths or a missing linker symlink.
flatpak build --readonly --env=PKG_CONFIG_PATH=/app/lib/pkgconfig "$out/build" sh -ec '
    flags=$(pkg-config --cflags --libs wpe-webkit-2.0 wpe-platform-headless-2.0)
    cc -x c -o /tmp/wpe-check - $flags
    /tmp/wpe-check
' <<'EOF'
#include <wpe/webkit.h>
#include <wpe/headless/wpe-headless.h>

int main(void)
{
    WPEDisplay *display = wpe_display_headless_new();
    if (!display)
        return 1;
    g_object_unref(display);
    return webkit_get_major_version() != WEBKIT_MAJOR_VERSION;
}
EOF

flatpak build-bundle "$out/repo" "$out/$id.flatpak" "$id" "$branch"
