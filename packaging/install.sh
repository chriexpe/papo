#!/usr/bin/env sh
# Installs a built papo-desktop and its desktop files under PREFIX, below DESTDIR when given.
# Every Linux package uses it: the Flatpak (PREFIX /app), the AUR PKGBUILD, the .deb and the
# .rpm (PREFIX /usr), so they install the same files.
#
# Usage: packaging/install.sh BINARY PREFIX [DESTDIR]
set -eu

[ $# -ge 2 ] || { echo "usage: $0 BINARY PREFIX [DESTDIR]" >&2; exit 2; }
binary="$1"
prefix="$2"
root="${3:-}$prefix"
app_id=io.github.chriexpe.Papo
here="$(cd "$(dirname "$0")" && pwd)"

install -Dm755 "$binary" "$root/bin/papo-desktop"
install -Dm644 "$here/$app_id.desktop" "$root/share/applications/$app_id.desktop"
install -Dm644 "$here/$app_id.metainfo.xml" "$root/share/metainfo/$app_id.metainfo.xml"
install -Dm644 "$here/../assets/icon.png" "$root/share/icons/hicolor/256x256/apps/$app_id.png"
for notice in "$here"/../crates/papo-call/notices/licenses/camera-effects/*; do
    install -Dm644 "$notice" "$root/share/licenses/papo-desktop/camera-effects/${notice##*/}"
done
