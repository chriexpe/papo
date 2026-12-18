# Papo 2.0.0 · Installation and known limitations

[Português (Brasil)](papo-2.pt-BR.md) · [Download Papo 2.0.0](https://github.com/chriexpe/papo-frontend/releases/tag/v2.0.0) · [See the interface](../README.md)

Papo connects to [self-hosted Papo servers](https://github.com/Papo-Chat/papo-backend). Have your server address and sign-in details ready.

## Install

Download the package for your device and its matching `.sha256` file. Compare the SHA-256 of the package with the value in that file. If they differ, stop and download it again.

### Android 12 or later · ARM64

Open the signed `Papo-2.0.0-android-arm64.apk` on your phone. Android may ask you to allow installation from the app that opened the file. Allow notifications if you want message alerts.

### Windows 10 22H2 or Windows 11 · x64

Run `Papo-2.0.0-windows-x86_64.exe`. The installer is unsigned, so Windows may show an unknown publisher warning. It installs for your user account without administrator access. Embedded web players require the Microsoft Edge WebView2 Runtime.

The installer includes GStreamer 1.28.9. It lacks the [1.28.10 security fixes](https://gstreamer.freedesktop.org/security/) for MP4 and H.264 parsing. Avoid opening media from untrusted sources.

### macOS 14 Sonoma or later · Apple silicon and Intel

Open `Papo-2.0.0-macos-universal.dmg` and drag Papo into Applications. The app is signed locally and is not notarized. If macOS blocks the first launch, verify the download, then go to **System Settings → Privacy & Security** and choose **Open Anyway** for Papo.

- macOS may ask for Keychain access to use your saved sign-in.
- Screen sharing requires screen recording permission. You may need to grant it again after an update.
- If Papo doesn't start at login, check **System Settings → General → Login Items**.

### Linux · x86_64

**Flatpak** works across distributions. Open the bundle in your software centre or run this command from the download directory.

```sh
flatpak install --user ./Papo-2.0.0-linux-x86_64.flatpak
```

**Arch Linux** users can build `papo-bin` with the release’s `PKGBUILD` and `papo-2.0.0-x86_64.tar.zst`. The archive is an input to the recipe. Review the recipe and run `makepkg -si` in the directory containing both files.

## Android notifications

Check notification permission in Android and notification settings for your Papo account. Firebase Cloud Messaging handles push for the selected account on each server. Other accounts and devices without push rely on a live connection and periodic checks, which Android can delay.

Server operators need a compatible Firebase configuration and [Android data-only delivery](https://github.com/Papo-Chat/papo-backend/pull/66). A relay must forward the data without adding a notification. Papo checks the message against your account settings before showing an alert.

## Known limitations

- **Messages.** The notifications inbox is available on Android only. You can copy links from preview cards, but direct links to messages and pictures are unavailable. Voice messages play as audio files at normal speed. Deleted custom emoji may stay in the picker until you reconnect.
- **Search.** Use `has:file` for attachments. Separate `has:image` and `has:video` filters and a single search across all of one person’s direct messages are unavailable. Results don't highlight matched words. The count covers only loaded results while more are available.
- **Media.** Image previews depend on metadata supplied by the server. External video posters omit the duration. Vimeo opens in a browser. On macOS, glass controls tint playing video without blurring it.
- **People and calls.** The member list groups people by online status. The oldest coloured role determines name colour. Calls take place in voice channels. Direct messages have no calls. Call duration and other participants’ sound-off status are unavailable. On systems with AMD graphics, Papo uses the CPU to encode camera and screen video.

[Report an issue](https://github.com/chriexpe/papo-frontend/issues) with the platform, Papo version and steps to reproduce it. Leave out private messages, server addresses and credentials.
