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
test -s "$files/lib/libWPEWebKit-2.0.so.1"
for process in WPEWebProcess WPENetworkProcess WPEGPUProcess; do
    test -x "$files/libexec/wpe-webkit-2.0/$process"
done
test ! -e "$files/ruby/bin/ruby"
flatpak build-bundle "$out/repo" "$out/$id.flatpak" "$id" "$branch"
