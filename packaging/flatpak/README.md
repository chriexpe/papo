# Building Papo for Flatpak

On x86-64 Linux, install Cargo, Flatpak, flatpak-builder, elfutils and ORAS 1.3.
Run these commands at the repository root.

```sh
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
scripts/papo-desktop-flatpak.sh --bundle Papo.flatpak
```

ORAS downloads the WPE BaseApp from GHCR by the OCI manifest digest in
`baseapp.lock`. For a private package, sign in with `oras login ghcr.io`
using a token with `read:packages`, or build WPE locally as described below.
The script replaces the user installation of `io.github.chriexpe.Papo.BaseApp`
on branch `26.08`. Flatpak copies its files into Papo at build time.
People installing the finished app need neither ORAS nor a separate BaseApp.

The BaseApp includes the WPE WebKit 2.0 headers and pkg-config files for
the headless backend. The build checks that a small C program compiles,
links and runs with `wpe-webkit-2.0` and `wpe-platform-headless-2.0` after
BaseApp cleanup. Papo removes the development files from its own bundle.

Freedesktop provides GStreamer. Until the runtime carries the required parser
fixes, the app builds the ISO MP4 and video parser plugins. The build loads
`qtdemux` and `h264parse` inside the finished app with the Platform runtime
and requires version 1.28.10 or newer for each.

## Building WPE locally

This path needs no GHCR access. Allow several hours for a cold WebKit build.
Set `PAPO_FLATPAK_JOBS` to adjust parallelism. The WPE build defaults to four jobs.

```sh
scripts/papo-desktop-flatpak-base.sh
scripts/papo-desktop-flatpak.sh --local-base --bundle Papo.flatpak
```

## Updating WPE

1. Update the BaseApp manifest and archive checksums. Keep its branch and
   the app's `base-version` aligned with the Freedesktop runtime.
2. Push the recipe change on a maintainer branch as the repository owner.
   The **Flatpak BaseApp** workflow builds it and publishes the single-file
   bundle to GHCR. Dispatch the workflow manually to refresh the same recipe
   after an SDK update.
3. Copy the line from the publish job summary into `packaging/flatpak/baseapp.lock`.
   The first field hashes the BaseApp manifest and build script. The second
   pins the published OCI manifest. Commit the lock and run the manual
   **release** workflow on that revision before merging.

Keep the tagged GHCR artifact while a release references its digest.
The app build fails on a stale pin or a failed download. It never falls
back to compiling WebKit.
