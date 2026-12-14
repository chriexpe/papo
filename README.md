# Papo

Clientes nativos para o [Papo](https://github.com/Papo-Chat/papo-backend), sem Electron: Android em Kotlin/Jetpack Compose e desktop em Rust com [Rune](https://github.com/anomalyco/rune), os dois sobre um SDK Rust comum.

> **Estado atual:** o cliente desktop está sendo reconstruído do zero sobre o SDK e ainda não tem versão publicada. O cliente egui anterior foi aposentado; o último código dele está na etiqueta `egui-final`. O Android continua publicado.

## Plataformas

| Plataforma | Arquitetura | Distribuição |
| --- | --- | --- |
| Android | arm64-v8a | APK assinado em [GitHub Releases](https://github.com/chriexpe/papo-frontend/releases) |
| Linux | — | em desenvolvimento |
| Windows 10 22H2 e Windows 11 | x64 | instalador por usuário em desenvolvimento |
| macOS | — | em desenvolvimento |

## Arquitetura

| Caminho | O quê |
| --- | --- |
| `crates/sdk/` | SDK do cliente: `api` (REST e gateway), `core` (contas, sincronização, estado, cache), `ui` (listas e timelines para as interfaces), `ffi` (UniFFI), `test-server` |
| `crates/papo-desktop/` | Cliente desktop |
| `crates/papo-call/` | Chamadas WebRTC/GStreamer |
| `android/compose/` | Cliente Android |

## Desenvolvimento

O projeto requer **Rust 1.99+**. No Linux, instale as dependências do sistema e rode os testes.

```bash
./scripts/deps.sh --install
cargo test --locked --workspace --exclude papo-desktop
cargo clippy --locked --workspace --exclude papo-desktop --all-targets -- -D warnings
```

No **Windows x64**, use o Rust MSVC, o Visual Studio Build Tools com C++ e o SDK do Windows, o GStreamer MSVC x64 com os arquivos de desenvolvimento e o WebView2 Runtime. No PowerShell, defina `GSTREAMER_1_0_ROOT_MSVC_X86_64` com o diretório do GStreamer e rode os comandos abaixo. Para gerar o instalador sem publicá-lo, instale também o Inno Setup 6 e execute `./scripts/papo-desktop-windows.ps1`.

```powershell
$gst = $env:GSTREAMER_1_0_ROOT_MSVC_X86_64
$env:PATH = "$gst\bin;$env:PATH"
$env:PKG_CONFIG_PATH = "$gst\lib\pkgconfig"
cargo run --locked -p papo-desktop
```

Android:

```bash
rustup target add aarch64-linux-android
cargo install cargo-ndk --locked
scripts/android-compose.sh --arm64 --run
```

Notificações por push (FCM) precisam da configuração do app Android no projeto Firebase, os campos do `google-services.json`. Ela não fica no repositório: vem do ambiente ou de `~/.gradle/gradle.properties`.

```properties
PAPO_FIREBASE_APP_ID=1:…:android:…      # client[].client_info.mobilesdk_app_id
PAPO_FIREBASE_API_KEY=AIza…             # client[].api_key[].current_key
PAPO_FIREBASE_PROJECT_ID=papo           # project_info.project_id
PAPO_FIREBASE_SENDER_ID=…               # project_info.project_number
```

Sem ela o APK sai sem FCM, e as notificações com o app fechado ficam com a verificação periódica do WorkManager.

## Licença

AGPL-3.0-or-later.
