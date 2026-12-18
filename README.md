<div align="center">

<img src="assets/icon.png" alt="Papo V2" width="76" />

# Papo V2

### Chat shouldn't need a browser engine.

A fast, deeply customizable, self-hosted Discord alternative — compiled natively for **Linux, Windows, macOS, and Android** on one shared Rust SDK. **Zero Electron.**

**English** · [Português (pt-BR)](README.pt-BR.md)

[The Craft](#desktop-without-the-bloat) · [Calls & AI Blur](#real-time-calls-zero-cloud-camera-blur) · [Media & Privacy](#built-in-media-studio--strict-anonymizer) · [Platforms](#four-platforms-one-rust-core) · [V1 → V2](#from-v1-to-v2) · [Build](#build-from-source)

<br />

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/hero-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/hero-light.webp" />
  <img src="assets/screenshots/hero-dark.webp" alt="Papo V2 on Desktop and Android" width="100%" />
</picture>

</div>

---

## Built like a native app, because it is one

Most modern chat clients ship an entire Chromium runtime per window and treat visual polish as an afterthought. **Papo V2** takes the opposite bet: a single shared Rust core driving **GPU-accelerated native UIs** on every platform, paired with self-hosted [Papo servers](https://github.com/Papo-Chat/papo-backend).

| | Desktop | Android |
| :--- | :--- | :--- |
| **UI & Rendering** | Rust + [Rune](https://github.com/anomalyco/rune) (`wgpu` / Vulkan, DirectComposition, Metal) | Kotlin + Jetpack Compose (`AGSL` shaders & Haze fallback) |
| **Shared Engine** | `crates/sdk/` + `crates/papo-call/` (direct Rust) | `crates/sdk/` via UniFFI (`libpapo_sdk_android.so`) |
| **Calls & Media** | WebRTC + GStreamer, native screen capture, inline web players | WebRTC + GStreamer, `MediaProjection`, Media3 / WebView players |
| **Camera AI** | On-device `bgmatte` + `rten` background blur & backdrops | Same on-device `bgmatte` + `rten` model, zero cloud upload |
| **Media & Privacy** | Fail-closed keep-list anonymizer, cropper, lossless trimmer & video compressor | Same shared Rust media pipeline & full-screen editors |
| **Visual System** | 4 themes · `0–100%` Liquid Glass · OKLCH disc · 16 presets + grain | 1-to-1 parity across themes, glass, presets, grain & typography |

---

## Desktop without the bloat

From true-black `OLED` to translucent `Liquid Glass`, every surface on Linux, Windows, and macOS renders directly on the GPU — with grouped photo galleries, inline YouTube & X/Twitter embeds, live call stages inside chat, an OKLCH colour disc, and a floating glass emoji/GIF/sticker picker.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-montage-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-montage-light.webp" />
  <img src="assets/screenshots/desktop-montage-dark.webp" alt="Papo V2 Desktop Bento showcase: main chat, in-chat call stage, OKLCH colour disc, AI background blur, and Liquid Glass picker" width="100%" />
</picture>

---

## Android that feels first-class

Not a watered-down companion app. The Jetpack Compose client speaks to the same Rust SDK through UniFFI and brings full visual and functional parity: Liquid Glass bars, OKLCH colour customization, grouped media, inline embeds, Hold-to-Talk calls, and System Picture-in-Picture.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/android-montage-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/android-montage-light.webp" />
  <img src="assets/screenshots/android-montage-dark.webp" alt="Papo V2 Android 5-phone showcase: Liquid Glass picker, OKLCH colour disc, main chat, calls with Hold to talk, and System PiP" width="100%" />
</picture>

<details>
<summary><strong>Explore the full Theme, Liquid Glass & Main Chat comparison gallery (Desktop + Android)</strong></summary>

<br />

#### Liquid Glass & Surfaces (`0% Solid` → `50% Frosted` → `100% Liquid` + Presets & Grain)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-glass-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-glass-light.webp" />
  <img src="assets/screenshots/desktop-glass-dark.webp" alt="Desktop Liquid Glass steps" width="100%" />
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/android-glass-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/android-glass-light.webp" />
  <img src="assets/screenshots/android-glass-dark.webp" alt="Android Liquid Glass steps" width="100%" />
</picture>

#### Four Themes in Appearance Settings (`OLED` · `Graphite` · `Light` · `Soft light`)

<img src="assets/screenshots/desktop-themes-settings.webp" alt="Desktop themes in Appearance Settings" width="100%" />
<img src="assets/screenshots/android-themes-settings.webp" alt="Android themes in Appearance Settings" width="100%" />

#### Themes, Colour Presets & Accents (`Emoji Picker + Composer`)

<img src="assets/screenshots/desktop-themes-picker.webp" alt="Desktop picker across themes, colour presets, and accents" width="100%" />
<img src="assets/screenshots/android-themes-picker.webp" alt="Android picker across themes, colour presets, and accents" width="100%" />

#### Full-Frame Main Chat (`#lounge`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-chat-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-chat-light.webp" />
  <img src="assets/screenshots/desktop-chat-dark.webp" alt="Desktop full chat capture" width="100%" />
</picture>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/android-chat-dark.webp" />
    <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/android-chat-light.webp" />
    <img src="assets/screenshots/android-chat-dark.webp" alt="Android full chat capture" width="380" />
  </picture>
</p>

</details>

---

## Real-time calls, zero-cloud camera blur

Voice channels, video cameras, and screen sharing run over a shared **WebRTC + GStreamer** pipeline with push-to-talk, echo cancellation, noise suppression, per-user volume, and four fluid call views: full stage, in-chat video overlay, Picture-in-Picture, and a compact voice pill.

Even better: **camera background blur and replacement run 100% locally** via `bgmatte` + `rten` inside the shared Rust core — supporting adjustable blur (`0–100%`), built-in backdrops (`Hills`, `Dusk`), or your own custom images up to 8 MB.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/camera-blur-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/camera-blur-light.webp" />
  <img src="assets/screenshots/camera-blur-dark.webp" alt="On-device AI camera background blur on Desktop and Android" width="100%" />
</picture>

<details>
<summary><strong>See all 4 call layouts on Desktop & Android (Stage · Overlay · PiP · Voice Pill)</strong></summary>

<br />

**Desktop**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-calls-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-calls-light.webp" />
  <img src="assets/screenshots/desktop-calls-dark.webp" alt="Desktop calls in 4 layouts" width="100%" />
</picture>

**Android**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/android-calls-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/android-calls-light.webp" />
  <img src="assets/screenshots/android-calls-dark.webp" alt="Android calls in 4 layouts" width="100%" />
</picture>

</details>

---

## Built-in media studio & strict anonymizer

Before a single byte leaves your device, Papo V2 lets you crop pictures, trim audio and video, compress oversized clips to an exact size ceiling, mark spoilers, and strip every hidden tag under a random filename — all driven by one shared Rust media pipeline across **Desktop and Android**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/media-editor-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/media-editor-light.webp" />
  <img src="assets/screenshots/media-editor-dark.webp" alt="Papo V2 built-in attachment editors: image crop and anonymize, video filmstrip trim and Fit to size compressor, and lossless audio waveform trimmer" width="100%" />
</picture>

- **Fail-closed keep-list anonymizer** — Rather than fragile EXIF blacklists, the Rust SDK rewrites containers to a strict keep-list and verifies every byte of the output (failing closed on formats it cannot clean, such as HEIC, TIFF, or RAW). It copies image pixels, colour profiles, animation frames, and A/V codec streams **without re-encoding** across `JPEG`, `PNG`, `GIF`, `WebP`, `Ogg` (Opus/Vorbis/FLAC), `WAV`, `FLAC`, `MP3`, `MP4`/`MOV`/`M4A`, and `Matroska`/`WebM`, always under a 15-character random filename. Toggle per attachment or enable by default in *Privacy & Security*.
- **Image cropper & rotator** — Non-destructive `Original`, `Free`, and `Square` framing with zoom, 90° rotation, and spoiler blur — also powering avatars, `3:1` banners, server icons, and animated custom emojis.
- **Lossless frame-snapped audio trimmer** — Interactive waveform editor that cuts between real codec frames with zero re-encoding (`Ogg Opus`, `WAV`, `FLAC`, and `M4A`), so the range you preview is byte-exact what gets sent.
- **Smart video trimmer & compressor** — Filmstrip trimming defaults to an instant **lossless keyframe cut**, or switch to frame-accurate cutting and bitrate-budget compression: `Original`, `Compact, keep quality` (only kept if it saves ≥ 20%), `Compact, smaller file` (caps at 30 fps first, then scales as needed), or `Fit to size` (pick an exact MB ceiling with a live size estimate before export, explicit consent before lowering resolution, and safe refusal rather than silently mangling 10-bit/HDR video).

---

## Four platforms, one Rust core

```mermaid
flowchart TD
    BE["papo-backend — Self-hosted server"]

    subgraph RUST["Shared Rust Core"]
        API["crates/sdk/api — REST / Gateway"]
        CORE["crates/sdk/core — Sync, Cache, AI Camera"]
        UI["crates/sdk/ui — Timelines, View Models"]
        CALL["crates/papo-call — WebRTC, GStreamer"]
        API --> CORE
        CORE --> UI
        CORE --> CALL
    end

    FFI["crates/sdk/ffi + android-native — UniFFI"]
    DESK["crates/papo-desktop — Rust + Rune (Linux, Windows, macOS)"]
    AND["android/compose — Kotlin + Jetpack Compose"]

    BE --> API
    UI --> DESK
    CALL --> DESK
    UI --> FFI
    CALL --> FFI
    FFI --> AND
```

| Platform | Target | Packaging |
| :--- | :--- | :--- |
| **Linux** | `x86_64` | Flatpak (`.flatpak`, bundled WPE WebKit, Freedesktop GStreamer, update check) · Arch AUR (`papo-bin`) |
| **Windows** | `x86_64` (Win 10 22H2 / Win 11) | Per-user `.exe` installer (no admin required, GStreamer bundled, uses WebView2) |
| **macOS** | Universal (`arm64` + `x86_64`, macOS 14+) | Universal `.dmg` (Apple silicon & Intel, Keychain, ScreenCaptureKit, update check) |
| **Android** | `arm64-v8a` | Signed `.apk` on [GitHub Releases](https://github.com/chriexpe/papo-frontend/releases) |

> Linux intentionally ships as **Flatpak** and **AUR** rather than `.deb`/`.rpm`/AppImage because most distros ship older GStreamer, echo-cancellation, and WPE WebKit builds than Papo V2 needs.

---

## From V1 to V2

Papo started as an experimental native desktop client written in `egui` alongside an early Android app. While V1 proved that a self-hosted chat client did not need Electron, scaling rich media, live video/screen calls, GPU glass shaders, and consistent multi-platform behavior required a cleaner foundation.

**Papo V2** is a ground-up evolution:
- **Retiring `egui`** — The legacy V1 `egui` desktop client has been retired; its final source tree remains preserved at the [`egui-final`](https://github.com/chriexpe/papo-frontend/tree/egui-final) git tag for returning visitors or historical reference.
- **One shared Rust SDK** — Sync, accounts, caching, timeline grouping, Gateway/REST networking, WebRTC calls, and on-device AI camera segmentation now live once in Rust (`crates/sdk/` and `crates/papo-call/`).
- **Two idiomatic native UIs** — Desktop was rebuilt from scratch on Rust + Rune for Linux, Windows, and macOS, while Android evolved into a full-featured Kotlin + Jetpack Compose client sharing the exact same design system, themes, Liquid Glass rendering, and call capabilities.

---

## Build from source

Requires **Rust 1.99+**.

<details open>
<summary><strong>Linux</strong></summary>

```bash
./scripts/deps.sh --install
cargo run --locked -p papo-desktop

# Checks
cargo test --locked --workspace --exclude papo-desktop
cargo clippy --locked --workspace --exclude papo-desktop --all-targets -- -D warnings
bash scripts/papo-desktop-check.sh
```

Packaging: [Flatpak build instructions](packaging/flatpak/README.md) · `scripts/papo-desktop-arch.sh`

</details>

<details>
<summary><strong>macOS (Apple silicon & Intel)</strong></summary>

```bash
brew install gstreamer pkgconf
cargo run --locked -p papo-desktop

# Universal .dmg
bash scripts/papo-desktop-macos.sh
```

</details>

<details>
<summary><strong>Windows (x64)</strong></summary>

Install Rust MSVC, Visual Studio Build Tools (C++ & Windows SDK), GStreamer MSVC `x64` (runtime + dev), and WebView2 Runtime:

```powershell
$gst = $env:GSTREAMER_1_0_ROOT_MSVC_X86_64
$env:PATH = "$gst\bin;$env:PATH"
$env:PKG_CONFIG_PATH = "$gst\lib\pkgconfig"
cargo run --locked -p papo-desktop
```

Local installer (requires Inno Setup 6): `./scripts/papo-desktop-windows.ps1`

</details>

<details>
<summary><strong>Android (arm64-v8a) & optional FCM</strong></summary>

```bash
rustup target add aarch64-linux-android
cargo install cargo-ndk --locked
scripts/android-compose.sh --arm64 --run
```

For FCM push notifications, supply `PAPO_FIREBASE_APP_ID`, `PAPO_FIREBASE_API_KEY`, `PAPO_FIREBASE_PROJECT_ID`, and `PAPO_FIREBASE_SENDER_ID` via environment variables or `~/.gradle/gradle.properties`. Debug builds use `PAPO_COMPOSE_FIREBASE_APP_ID` for their separate app ID. Push requires a backend with [Android data-only delivery](https://github.com/Papo-Chat/papo-backend/pull/66) and a relay that preserves it, or direct FCM delivery. The selected account on each server owns the device token. Builds without Firebase use live delivery and periodic WorkManager checks.

</details>

---

<div align="center">

Licensed under [AGPL-3.0-or-later](LICENSE) · Self-hosted server at [Papo-Chat/papo-backend](https://github.com/Papo-Chat/papo-backend)

</div>
