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
# PAPO_GIPHY_API_KEY to build with GIF search, and PAPO_UPDATES_FROM=github for the build the
# release attaches (it checks GitHub for updates).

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

# rune-paint's build script reads Rune's shaders from its sibling `../rune-render/`, or from its
# own `shaders/` as a published crate has them. Vendored, the siblings sit in versioned folders
# (`rune-render-0.0.1`), so the shaders go into rune-paint's own folder. Cargo checks only the
# files a vendored crate's checksum lists, so the added ones pass.
for paint in "$vendor"/rune-paint-*/; do
    mkdir -p "$paint/shaders"
    cp "$vendor"/rune-render-*/src/shaders/*.wgsl "$paint/shaders/"
done

# Values compiled in that the manifest can't name: the GIPHY key (a secret) and
# PAPO_UPDATES_FROM (set only by the release CI, so only its build checks for updates). The build
# sources this file; it sits with the vendored crates, outside git, readable by this user only.
build_env="$vendor/build-env"
(umask 077 && : > "$build_env")
for name in PAPO_GIPHY_API_KEY PAPO_UPDATES_FROM; do
    value="${!name:-}"
    [ -n "$value" ] || continue
    # Plain words only, so the file needs no quoting; the value itself is never printed.
    if [[ ! "$value" =~ ^[A-Za-z0-9_-]+$ ]]; then
        echo "$name holds characters a build value can't" >&2
        exit 2
    fi
    printf 'export %s=%s\n' "$name" "$value" >> "$build_env"
done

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
