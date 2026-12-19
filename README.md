<div align="center">

<img src="assets/icon.png" alt="Papo V2" width="76" />

# Papo V2

### Text, voice and video on your own server

Papo is a self-hosted Discord alternative with native apps for **Linux, Windows, macOS and Android**. Connect to a [Papo server](https://github.com/Papo-Chat/papo-backend) to chat, share files and join voice channels.

**English** · [Português (pt-BR)](README.pt-BR.md)

**[Download Papo 2](https://github.com/chriexpe/papo-frontend/releases/latest)** · [Installation, notifications and known limitations](packaging/papo-2.md)

[Desktop](#desktop) · [Android](#android) · [Calls](#calls-and-camera-effects) · [Media and privacy](#media-and-privacy) · [Platforms](#four-platforms-one-rust-core) · [Build](#build-from-source)

<br />

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/hero-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/hero-light.webp" />
  <img src="assets/screenshots/hero-dark.webp" alt="Papo V2 on Desktop and Android" width="100%" />
</picture>

</div>

---

## Native apps, shared Rust SDK

Both apps use the same Rust SDK for accounts, message history and sync. They render chat natively without Electron. Embedded players for services such as YouTube use a web view.

| | Desktop | Android |
| :--- | :--- | :--- |
| **Interface** | Rust + [Rune](https://github.com/anomalyco/rune) | Kotlin + Jetpack Compose |
| **Rust integration** | Directly through `crates/sdk` and `crates/papo-call` | UniFFI and JNI in `libpapo_sdk_android.so` |
| **Calls** | WebRTC and GStreamer with native screen capture | WebRTC and GStreamer with Android MediaProjection |
| **Audio and video playback** | GStreamer | Media3 |
| **Embedded web players** | WPE WebKit on Linux, WebView2 on Windows, WKWebView on macOS | Android WebView |
| **Video export** | FFmpeg and ffprobe on Linux and macOS, unavailable on Windows | GStreamer bundled with the app |

---

## Desktop

Keep a call in view while you browse a photo gallery or read a post. On supported link previews, choose **Read more** to open the full post in Papo. When replying, turn off **@** to skip mentioning the author.

In **Appearance**, choose OLED, Graphite, Light or Soft light. Preview your accent colour on the OKLCH disc and adjust the transparency and grain of Liquid Glass.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-montage-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-montage-light.webp" />
  <img src="assets/screenshots/desktop-montage-dark.webp" alt="Papo V2 Desktop Bento showcase: main chat, in-chat call stage, OKLCH colour disc, AI background blur, and Liquid Glass picker" width="100%" />
</picture>

---

## Android

Use **Hold to talk** in voice channels and keep video visible over other apps with Android’s picture-in-picture mode. The notifications inbox is currently exclusive to Android.

On servers configured for Firebase Cloud Messaging, the selected account on each server receives push notifications. Other accounts rely on a live connection and periodic background checks, which Android can delay.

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

## Calls and camera effects

Join a voice channel to talk, turn on your camera or share your screen. Keep the camera on while presenting, spotlight a shared screen or adjust each person’s volume. Papo supports push-to-talk and uses GStreamer’s `webrtcdsp` plugin for echo cancellation and noise suppression when available. Direct messages don’t support calls.

**Background blur and replacement run on your device.** The call engine uses [MediaPipe models](crates/papo-call/models/README.md) with RTen to separate you from the background. Adjust the blur, choose Hills or Dusk, or use your own image up to 8 MiB.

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

## Media and privacy

Before sending an attachment, you can crop or rotate an image, mark a spoiler or trim a recording. The available edits depend on the file format and the device.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/media-editor-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/media-editor-light.webp" />
  <img src="assets/screenshots/media-editor-dark.webp" alt="Papo V2 built-in attachment editors: image crop and anonymize, video filmstrip trim and Fit to size compressor, and lossless audio waveform trimmer" width="100%" />
</picture>

- **Anonymize** removes metadata from supported photos, audio and video and gives the file a random name. If you require anonymization for a file and Papo can’t clean it, Papo stops the upload. The automatic setting leaves documents and text files unchanged, including their names and metadata.
- **Audio trimming** snaps the selection to sample or codec frame boundaries for supported WAV, FLAC and Ogg Opus recordings. Trimming M4A requires the platform’s media exporter.
- **Video trimming** can start at the preceding keyframe to avoid re-encoding. An exact cut can require re-encoding. **Fit to size** estimates the output against a maximum size and asks before reducing resolution.
- **Desktop export** requires FFmpeg and ffprobe in a supported system directory. Compression also requires H.264 and AAC encoding. The Windows build can play videos but can’t export edited clips.

---

## Four platforms, one Rust core

```mermaid
flowchart TD
    BE["papo-backend — Self-hosted server"]

    subgraph RUST["Shared Rust Core"]
        API["crates/sdk/api — REST / Gateway"]
        CORE["crates/sdk/core — Sync, cache, attachment edits"]
        UI["crates/sdk/ui — Timelines, view models"]
        CALL["crates/papo-call — WebRTC, GStreamer, camera effects"]
        API --> CORE
        CORE --> UI
        CORE --> CALL
    end

    FFI["crates/sdk/ffi — UniFFI"]
    NATIVE["crates/sdk/android-native — libpapo_sdk_android.so"]
    SDK["android/sdk — Kotlin bindings and JNI bridge"]
    DESK["crates/papo-desktop — Rust + Rune (Linux, Windows, macOS)"]
    AND["android/compose — Kotlin + Jetpack Compose"]

    BE --> API
    UI --> DESK
    CALL --> DESK
    UI --> FFI
    FFI --> NATIVE
    CALL --> NATIVE
    NATIVE --> SDK
    SDK --> AND
```

| Platform | Target | Packaging |
| :--- | :--- | :--- |
| **Linux** | `x86_64` | Flatpak bundle with WPE WebKit |
| **Arch Linux** | `x86_64` | Build `papo-bin` from the release’s `PKGBUILD` and `.tar.zst` |
| **Windows 10 22H2 or 11** | `x86_64` | Unsigned per-user `.exe` installer with GStreamer |
| **macOS 14+** | Apple silicon and Intel | Universal `.dmg`, signed ad hoc and not notarized |
| **Android 12+** | `arm64-v8a` | Signed `.apk` |

Download your package and its matching `.sha256` file from [GitHub Releases](https://github.com/chriexpe/papo-frontend/releases/latest). See the [installation guide](packaging/papo-2.md) for verification, permissions and platform-specific limitations.

---

## From V1 to V2

**Upgrading from 0.9.0?** Papo 2 starts with a fresh local profile. Add your servers and sign in again. Drafts and messages waiting to be sent don’t carry over.

Papo 2 replaces the original `egui` desktop client with a new interface built in Rune. The desktop and Android apps now share account management, sync, timelines and calls. The final `egui` source is available under the [`egui-final`](https://github.com/chriexpe/papo-frontend/tree/egui-final) tag.

---

## Build from source

Use **Rust 1.99+** and run the commands from the repository root. To enable GIF search in your build, set `PAPO_GIPHY_API_KEY` before compiling.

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

[Build a Flatpak](packaging/flatpak/README.md) · [Build the Arch archive](scripts/papo-desktop-arch.sh)

</details>

<details>
<summary><strong>macOS (Apple silicon & Intel)</strong></summary>

Install the Xcode command line tools and Homebrew. The provisioning script verifies and installs the official universal GStreamer framework using `sudo`.

```bash
brew install dbus pkgconf
scripts/papo-desktop-macos.sh --provision-only
framework=/Library/Frameworks/GStreamer.framework/Versions/1.0
PKG_CONFIG_PATH="$framework/lib/pkgconfig" \
RUSTFLAGS="-C link-arg=-Wl,-rpath,$framework/lib" \
GST_PLUGIN_SYSTEM_PATH_1_0="$framework/lib/gstreamer-1.0" \
GST_PLUGIN_SCANNER_1_0="$framework/libexec/gstreamer-1.0/gst-plugin-scanner" \
cargo run --locked -p papo-desktop
```

With the framework installed, build a universal DMG for both architectures.

```bash
rustup target add aarch64-apple-darwin x86_64-apple-darwin
scripts/papo-desktop-macos.sh
```

</details>

<details>
<summary><strong>Windows (x64)</strong></summary>

Install the Rust MSVC toolchain, Visual Studio Build Tools with C++ and the Windows SDK, the x64 GStreamer MSVC development kit and the WebView2 Runtime. Set `GSTREAMER_1_0_ROOT_MSVC_X86_64` to the kit’s installation directory.

```powershell
$gst = $env:GSTREAMER_1_0_ROOT_MSVC_X86_64
$env:PATH = "$gst\bin;$env:PATH"
$env:PKG_CONFIG_PATH = "$gst\lib\pkgconfig"
cargo run --locked -p papo-desktop
```

To build the installer, install Inno Setup 6 and run `./scripts/papo-desktop-windows.ps1`.

</details>

<details>
<summary><strong>Android (arm64-v8a) & optional FCM</strong></summary>

Set `JAVA_HOME` to JDK 21 and `ANDROID_HOME` to your Android SDK. Install SDK platforms 37.0 and 37.2, Build Tools 37.0.0, NDK 30.0.16248370, `pkg-config` and libclang. Extract the [GStreamer Android SDK used by CI](.github/actions/provision-gstreamer-android/action.yml) and set `GSTREAMER_ROOT_ANDROID` to the directory containing `arm64/`.

```bash
rustup target add aarch64-linux-android
cargo install cargo-ndk --locked --version 4.1.2
scripts/android-compose.sh --arm64
```

Add `--run` to install and launch the debug APK on a connected ARM64 device.

**Optional Firebase push.** Set `PAPO_FIREBASE_API_KEY`, `PAPO_FIREBASE_PROJECT_ID` and `PAPO_FIREBASE_SENDER_ID` in the environment or `~/.gradle/gradle.properties`. Use `PAPO_COMPOSE_FIREBASE_APP_ID` for debug builds and `PAPO_FIREBASE_APP_ID` for release builds. The backend and any relay must support [data-only Android messages](https://github.com/Papo-Chat/papo-backend/pull/66). Builds without Firebase use live delivery and periodic WorkManager checks.

</details>

---

<div align="center">

Licensed under [AGPL-3.0-or-later](LICENSE) · Self-hosted server at [Papo-Chat/papo-backend](https://github.com/Papo-Chat/papo-backend)

</div>
