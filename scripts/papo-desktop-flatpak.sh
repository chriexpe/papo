#!/usr/bin/env bash
# Builds the desktop client's Flatpak from this checkout
# (`packaging/flatpak/io.github.chriexpe.Papo.yml`).
#
# The build runs without the network, so the crates `Cargo.lock` names, Rune's git pin
# included, are vendored first into `packaging/flatpak/vendor/` with the Cargo source
# configuration the build installs. flatpak-builder's state, build directory and repository
# live under target/flatpak/. WPE comes from a separately built BaseApp.
#
# Usage: scripts/papo-desktop-flatpak.sh [--local-base] [--install] [--bundle FILE]
#   --local-base    use the repository produced by papo-desktop-flatpak-base.sh
#   --install       install Papo into the user's Flatpak installation
#   --bundle FILE   also write a single-file bundle that installs the runtime from Flathub
# Set PAPO_FLATPAK_JOBS to limit parallel build jobs,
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
local_base=false
while [ $# -gt 0 ]; do
    case "$1" in
        --install) install=true ;;
        --local-base) local_base=true ;;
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

# A different checkout may have installed another WPE build on this same branch.
install_base=(flatpak install --user --noninteractive --no-deps --reinstall)
if $local_base; then
    branch=$(awk -F"'" '/^base-version:/ {print $2}' "$manifest")
    test -n "$branch"
    "${install_base[@]}" "$root/target/flatpak-base/repo" "app/$app_id.BaseApp/$(flatpak --default-arch)/$branch"
else
    source_hash=$(scripts/papo-desktop-flatpak-base.sh --source-hash)
    lock=packaging/flatpak/baseapp.lock
    if [[ ! -f "$lock" ]] || [[ ! $(<"$lock") =~ ^"$source_hash "(sha256:[0-9a-f]{64})$ ]]; then
        echo "Missing or stale WPE BaseApp pin. Use the Flatpak BaseApp workflow or --local-base." >&2
        exit 1
    fi
    digest=${BASH_REMATCH[1]}
    download=$(mktemp -d)
    trap 'rm -rf -- "$download"' EXIT
    oras pull "ghcr.io/chriexpe/papo-frontend/flatpak-baseapp@$digest" --output "$download"
    "${install_base[@]}" --bundle "$download/$app_id.BaseApp.flatpak"
fi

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
    --install-deps-from=flathub
    --state-dir="$out/state"
    --repo="$out/repo"
)
if [ -n "${PAPO_FLATPAK_JOBS:-}" ]; then
    builder_args+=(--jobs="$PAPO_FLATPAK_JOBS")
fi

flatpak-builder "${builder_args[@]}" "$out/build" "$manifest"

bash scripts/flatpak-media.sh "$out/build"

if [ -n "$bundle" ]; then
    flatpak build-bundle \
        --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
        "$out/repo" "$bundle" "$app_id"
fi

if $install; then
    flatpak install --user --noninteractive --reinstall "$out/repo" "$app_id"
fi
