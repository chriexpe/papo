#!/usr/bin/env sh
# Builds the tarball the AUR package `papo-bin` installs, inside an `archlinux` container; run
# by scripts/papo-desktop-arch.sh (release CI and local tests), never on a host. Compiled here
# rather than on the user's machine so the release's GIPHY key stays a CI secret.
#
# Mounts: the source read-only at /src, the tarball out at /out, and /cache for the toolchain,
# Cargo's downloads and the build between runs. HOST_UID and HOST_GID get /out and /cache back;
# PAPO_GIPHY_API_KEY, when set, gives the build its GIF search.
set -eu

# The toolchain the Flatpak manifest pins (packaging/flatpak/io.github.chriexpe.Papo.yml).
rust=rust-1.99.1-x86_64-unknown-linux-gnu
rust_sha256=231fcae47ee950621374725b5fc3b5441d2fbda2955ac45dd7dc816d8876cfe7

# scripts/deps.sh prints "sudo pacman -S --needed <packages>" for Arch.
packages="$(sh /src/scripts/deps.sh --command | cut -d' ' -f5-)"
# shellcheck disable=SC2086
pacman -Syu --noconfirm --needed curl zstd $packages

if [ ! -x /cache/rust/bin/cargo ]; then
    curl -sSfL -o /tmp/rust.tar.xz "https://static.rust-lang.org/dist/$rust.tar.xz"
    echo "$rust_sha256  /tmp/rust.tar.xz" | sha256sum -c -
    tar -xJf /tmp/rust.tar.xz -C /tmp
    "/tmp/$rust/install.sh" --prefix=/cache/rust \
        --components=rustc,cargo,rust-std-x86_64-unknown-linux-gnu --disable-ldconfig
fi

mkdir /build
tar -C /src --exclude=./target --exclude=./.git --exclude=./packaging/flatpak/vendor -cf - . |
    tar -C /build -xf -
cd /build
version="$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -n1)"

PATH="/cache/rust/bin:$PATH" CARGO_HOME=/cache/cargo CARGO_TARGET_DIR=/cache/target \
    cargo build --release --locked -p papo-desktop
packaging/install.sh /cache/target/release/papo-desktop /usr /stage

tarball="papo-$version-x86_64.tar.zst"
tar -C /stage --owner=0 --group=0 --numeric-owner -cf - usr | zstd -q -19 -T0 > "/out/$tarball"
(cd /out && sha256sum "$tarball" > "$tarball.sha256")

chown -R "${HOST_UID:-0}:${HOST_GID:-0}" /out /cache
