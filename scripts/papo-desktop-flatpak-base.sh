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
flatpak build-bundle "$out/repo" "$out/$id.flatpak" "$id" "$branch"
