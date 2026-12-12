#!/usr/bin/env bash
# Builds the desktop client's Flatpak from this checkout
# (`packaging/flatpak/io.github.chriexpe.Papo.yml`).
#
# The build runs without the network, so the crates `Cargo.lock` names, Rune's git pin
# included, are vendored first into `packaging/flatpak/vendor/` with the Cargo source
# configuration the build installs. flatpak-builder's state, build directory and repository
# live under `target/flatpak/`; its module cache (and ccache, there too) keeps WPE WebKit's long
# build across runs.
#
# Usage: scripts/papo-desktop-flatpak.sh [--install] [--bundle FILE]
#   --install      install the result into the user's Flatpak installation
#   --bundle FILE  also write a single-file bundle that installs the runtime from Flathub
# Set PAPO_FLATPAK_JOBS to limit parallel build jobs (WebKit needs about 2 GiB a job), and
# PAPO_GIPHY_API_KEY to build with GIF search.

set -euo pipefail

app_id=io.github.chriexpe.Papo
root="$(cd "$(dirname "$0")/.." && pwd)"
manifest="$root/packaging/flatpak/$app_id.yml"
vendor="packaging/flatpak/vendor"
out="$root/target/flatpak"

install=false
bundle=""
while [ $# -gt 0 ]; do
    case "$1" in
        --install) install=true ;;
        --bundle)
            [ $# -ge 2 ] || { echo "--bundle needs a file name" >&2; exit 2; }
            bundle="$2"
            shift
            ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

cd "$root"

# `cargo vendor` prints the source replacement that points Cargo at the vendored copies.
config="$(cargo vendor --locked --versioned-dirs "$vendor")"
printf '%s\n' "$config" > "$vendor/cargo-config.toml"

# GIF search needs a GIPHY key compiled in. The manifest can't name a secret, so the build reads
# it from this file (empty without a key); it sits with the vendored crates, outside git.
(umask 077 && printf '%s' "${PAPO_GIPHY_API_KEY:-}" > "$vendor/giphy-key")

builder_args=(
    --user
    --force-clean
    # Compiled objects outlive a module's cache entry, so a change above WebKit doesn't
    # recompile all of it.
    --ccache
    --install-deps-from=flathub
    --state-dir="$out/state"
    --repo="$out/repo"
)
if [ -n "${PAPO_FLATPAK_JOBS:-}" ]; then
    builder_args+=(--jobs="$PAPO_FLATPAK_JOBS")
fi
if $install; then
    builder_args+=(--install)
fi

flatpak-builder "${builder_args[@]}" "$out/build" "$manifest"

if [ -n "$bundle" ]; then
    flatpak build-bundle \
        --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
        "$out/repo" "$bundle" "$app_id"
fi
