#!/usr/bin/env bash
# Builds the tarball the AUR package `papo-bin` installs (packaging/aur/build-tarball.sh) in an
# `archlinux` container, from this checkout. The tarball and its .sha256 land in
# `target/arch/`; the container's toolchain, downloads and build are kept in
# `target/arch/cache` between runs. PAPO_GIPHY_API_KEY, when set, is passed to the build.
#
# Usage: scripts/papo-desktop-arch.sh

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/target/arch"
mkdir -p "$out/cache"

env_args=(-e "HOST_UID=$(id -u)" -e "HOST_GID=$(id -g)")
if [ -n "${PAPO_GIPHY_API_KEY:-}" ]; then
    # Named without a value, so the key never shows in the process list.
    env_args+=(-e PAPO_GIPHY_API_KEY)
fi

docker run --rm \
    -v "$root:/src:ro" \
    -v "$out:/out" \
    -v "$out/cache:/cache" \
    "${env_args[@]}" \
    archlinux:latest sh /src/packaging/aur/build-tarball.sh
