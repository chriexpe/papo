<div align="center">

<img src="assets/icon.png" alt="Papo V2" width="76" />

# Papo V2

### Texto, voz e vídeo no seu próprio servidor

O Papo é uma alternativa ao Discord que você pode hospedar, com aplicativos nativos para **Linux, Windows, macOS e Android**. Conecte-se a um [servidor Papo](https://github.com/Papo-Chat/papo-backend) para conversar, compartilhar arquivos e entrar em canais de voz.

[English](README.md) · **Português (pt-BR)**

**[Baixar o Papo 2](https://github.com/chriexpe/papo-frontend/releases/latest)** · [Instalação, notificações e limitações conhecidas](packaging/papo-2.pt-BR.md)

[Desktop](#desktop) · [Android](#android) · [Chamadas](#chamadas-e-efeitos-de-câmera) · [Mídia e privacidade](#mídia-e-privacidade) · [Plataformas](#quatro-plataformas-um-núcleo-em-rust) · [Compilar](#compilando-do-código-fonte)

<br />

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/hero-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/hero-light.webp" />
  <img src="assets/screenshots/hero-dark.webp" alt="Papo V2 no Desktop e no Android" width="100%" />
</picture>

</div>

---

## Aplicativos nativos com um SDK em Rust

Os dois aplicativos usam o mesmo SDK em Rust para gerenciar contas, histórico e sincronização. A interface do chat é nativa, sem Electron. Players integrados de serviços como o YouTube usam uma WebView.

| | Desktop | Android |
| :--- | :--- | :--- |
| **Interface** | Rust + [Rune](https://github.com/anomalyco/rune) | Kotlin + Jetpack Compose |
| **Integração com Rust** | Acesso direto a `crates/sdk` e `crates/papo-call` | UniFFI e JNI em `libpapo_sdk_android.so` |
| **Chamadas** | WebRTC e GStreamer com captura de tela nativa | WebRTC e GStreamer com MediaProjection do Android |
| **Reprodução de áudio e vídeo** | GStreamer | Media3 |
| **Players da web integrados** | WPE WebKit no Linux, WebView2 no Windows e WKWebView no macOS | WebView do Android |
| **Exportação de vídeo** | FFmpeg e ffprobe no Linux e no macOS, indisponível no Windows | GStreamer incluído no aplicativo |

---

## Desktop

Acompanhe a chamada enquanto navega pela galeria de fotos ou lê uma publicação. Nas prévias de links compatíveis, escolha **Ler mais** para abrir o texto completo no Papo. Ao responder, desligue o **@** se preferir não mencionar a pessoa.

Em **Aparência**, escolha OLED, Grafite, Claro ou Claro suave. Veja a prévia da cor de destaque no disco OKLCH e ajuste a transparência e a textura do Liquid Glass.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-montage-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-montage-light.webp" />
  <img src="assets/screenshots/desktop-montage-dark.webp" alt="Vitrine do Papo V2 Desktop: chat principal, palco de chamada no chat, disco de cores OKLCH, desfoque de fundo com IA e seletor em Liquid Glass" width="100%" />
</picture>

---

## Android

Use **Segure para falar** nos canais de voz e acompanhe o vídeo em uma janela flutuante sobre outros aplicativos. A caixa de notificações está disponível apenas no Android.

Nos servidores configurados para o Firebase Cloud Messaging, a conta selecionada em cada servidor recebe notificações push. As outras contas dependem da conexão em tempo real e de verificações periódicas em segundo plano, que o Android pode atrasar.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/android-montage-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/android-montage-light.webp" />
  <img src="assets/screenshots/android-montage-dark.webp" alt="Vitrine do Papo V2 Android: seletor em Liquid Glass, disco OKLCH, chat principal, chamadas com Segurar para falar e PiP do sistema" width="100%" />
</picture>

<details>
<summary><strong>Explorar a galeria completa de Temas, Liquid Glass e Chat principal (Desktop + Android)</strong></summary>

<br />

#### Liquid Glass e Superfícies (`0% Sólido` → `50% Fosco` → `100% Líquido` + Presets e Granulação)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-glass-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-glass-light.webp" />
  <img src="assets/screenshots/desktop-glass-dark.webp" alt="Níveis de Liquid Glass no Desktop" width="100%" />
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/android-glass-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/android-glass-light.webp" />
  <img src="assets/screenshots/android-glass-dark.webp" alt="Níveis de Liquid Glass no Android" width="100%" />
</picture>

#### Quatro temas em Aparência (`OLED` · `Grafite` · `Claro` · `Claro suave`)

<img src="assets/screenshots/desktop-themes-settings.webp" alt="Temas do Desktop em Configurações de Aparência" width="100%" />
<img src="assets/screenshots/android-themes-settings.webp" alt="Temas do Android em Configurações de Aparência" width="100%" />

#### Temas, Presets de Cor e Destaques (`Seletor de emojis + Compositor`)

<img src="assets/screenshots/desktop-themes-picker.webp" alt="Seletor do Desktop em quatro combinações de tema, preset e cor de destaque" width="100%" />
<img src="assets/screenshots/android-themes-picker.webp" alt="Seletor do Android em quatro combinações de tema, preset e cor de destaque" width="100%" />

#### Chat Principal em Tela Cheia (`#lounge`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-chat-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-chat-light.webp" />
  <img src="assets/screenshots/desktop-chat-dark.webp" alt="Captura completa do chat no Desktop" width="100%" />
</picture>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/android-chat-dark.webp" />
    <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/android-chat-light.webp" />
    <img src="assets/screenshots/android-chat-dark.webp" alt="Captura completa do chat no Android" width="380" />
  </picture>
</p>

</details>

---

## Chamadas e efeitos de câmera

Entre em um canal de voz para conversar, ligar a câmera ou compartilhar a tela. Mantenha a câmera ligada durante a apresentação, destaque a tela compartilhada ou ajuste o volume de cada pessoa. O Papo oferece a opção de pressionar uma tecla para falar e usa o plugin `webrtcdsp` do GStreamer para cancelar o eco e reduzir o ruído quando disponível. As mensagens diretas não têm chamadas.

**O desfoque e a troca de fundo acontecem no próprio aparelho.** O Papo usa [modelos do MediaPipe](crates/papo-call/models/README.md) com o RTen para separar você do fundo. Ajuste o desfoque, escolha um dos dois fundos disponíveis ou use uma imagem sua de até 8 MiB.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/camera-blur-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/camera-blur-light.webp" />
  <img src="assets/screenshots/camera-blur-dark.webp" alt="Desfoque de fundo da câmera com IA local no Desktop e no Android" width="100%" />
</picture>

<details>
<summary><strong>Ver todos os 4 formatos de chamada no Desktop e no Android (Palco · Overlay · PiP · Pílula)</strong></summary>

<br />

**Desktop**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-calls-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-calls-light.webp" />
  <img src="assets/screenshots/desktop-calls-dark.webp" alt="Chamadas no Desktop em 4 formatos" width="100%" />
</picture>

**Android**

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/android-calls-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/android-calls-light.webp" />
  <img src="assets/screenshots/android-calls-dark.webp" alt="Chamadas no Android em 4 formatos" width="100%" />
</picture>

</details>

---

## Mídia e privacidade

Antes de enviar um anexo, você pode recortar ou girar uma imagem, marcar um spoiler ou cortar uma gravação. As opções de edição dependem do formato do arquivo e do aparelho.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/media-editor-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/media-editor-light.webp" />
  <img src="assets/screenshots/media-editor-dark.webp" alt="Editores de anexo integrados do Papo V2: recorte e anonimização de imagem, corte em tira de quadros e compressor de vídeo Ajustar ao tamanho, e corte de áudio por forma de onda sem perdas" width="100%" />
</picture>

- **Anonimizar** remove metadados de fotos, áudios e vídeos compatíveis e dá um nome aleatório ao arquivo. Se você exigir a anonimização de um anexo e o Papo não conseguir processá-lo, o envio é interrompido. A opção automática mantém documentos e arquivos de texto intactos, inclusive os nomes e metadados.
- **Corte de áudio** ajusta o trecho aos limites das amostras ou dos quadros do codec em gravações compatíveis em WAV, FLAC e Ogg Opus. O corte de M4A depende do exportador de mídia da plataforma.
- **Corte de vídeo** pode começar no quadro-chave anterior para evitar a recodificação. Um corte exato pode exigir recodificação. **Ajustar ao tamanho** estima o tamanho do arquivo em relação ao limite escolhido e pede sua autorização antes de reduzir a resolução.
- **Exportação no desktop** exige FFmpeg e ffprobe em um diretório do sistema reconhecido pelo Papo. A compressão também exige codificação em H.264 e AAC. No Windows, é possível reproduzir vídeos, mas não exportar trechos editados.

---

## Quatro plataformas, um núcleo em Rust

```mermaid
flowchart TD
    BE["papo-backend — Servidor auto-hospedado"]

    subgraph RUST["Núcleo Rust Compartilhado"]
        API["crates/sdk/api — REST / Gateway"]
        CORE["crates/sdk/core — Sincronização, cache e edição de anexos"]
        UI["crates/sdk/ui — Conversas e modelos de tela"]
        CALL["crates/papo-call — WebRTC, GStreamer e efeitos de câmera"]
        API --> CORE
        CORE --> UI
        CORE --> CALL
    end

    FFI["crates/sdk/ffi — UniFFI"]
    NATIVE["crates/sdk/android-native — libpapo_sdk_android.so"]
    SDK["android/sdk — Integração Kotlin e ponte JNI"]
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

| Plataforma | Arquitetura | Empacotamento |
| :--- | :--- | :--- |
| **Linux** | `x86_64` | Pacote Flatpak com WPE WebKit |
| **Arch Linux** | `x86_64` | Monte o pacote `papo-bin` com o `PKGBUILD` e o `.tar.zst` da versão |
| **Windows 10 22H2 ou 11** | `x86_64` | Instalador `.exe` por usuário, sem assinatura digital e com GStreamer incluído |
| **macOS 14+** | Apple silicon e Intel | `.dmg` universal com assinatura local, sem notarização |
| **Android 12+** | `arm64-v8a` | `.apk` assinado |

Baixe o pacote e o arquivo `.sha256` correspondente no [GitHub Releases](https://github.com/chriexpe/papo-frontend/releases/latest). Consulte o [guia de instalação](packaging/papo-2.pt-BR.md) para verificar o download e conhecer as permissões e limitações de cada plataforma.

---

## Da V1 para a V2

**Vai atualizar da versão 0.9.0?** O Papo 2 começa com um novo perfil local. Adicione seus servidores e entre nas contas novamente. Rascunhos e mensagens com envio pendente não são transferidos.

O Papo 2 substitui o cliente de desktop em `egui` por uma nova interface em Rune. O desktop e o Android agora compartilham o gerenciamento de contas, a sincronização, o histórico de mensagens e as chamadas. A última versão do código em `egui` está na tag [`egui-final`](https://github.com/chriexpe/papo-frontend/tree/egui-final).

---

## Compilando do código-fonte

Use **Rust 1.99+** e execute os comandos na raiz do repositório. Para ativar a busca de GIFs, defina `PAPO_GIPHY_API_KEY` antes de compilar.

<details open>
<summary><strong>Linux</strong></summary>

```bash
./scripts/deps.sh --install
cargo run --locked -p papo-desktop

# Verificações
cargo test --locked --workspace --exclude papo-desktop
cargo clippy --locked --workspace --exclude papo-desktop --all-targets -- -D warnings
bash scripts/papo-desktop-check.sh
```

[Compilar o Flatpak](packaging/flatpak/README.md) · [Gerar o arquivo para Arch](scripts/papo-desktop-arch.sh)

</details>

<details>
<summary><strong>macOS (Apple silicon e Intel)</strong></summary>

Instale as ferramentas de linha de comando do Xcode e o Homebrew. O script verifica e instala o framework universal oficial do GStreamer com `sudo`.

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

Com o framework instalado, gere um DMG universal para as duas arquiteturas.

```bash
rustup target add aarch64-apple-darwin x86_64-apple-darwin
scripts/papo-desktop-macos.sh
```

</details>

<details>
<summary><strong>Windows (x64)</strong></summary>

Instale o Rust para MSVC, o Visual Studio Build Tools com C++ e o SDK do Windows, o kit de desenvolvimento GStreamer MSVC x64 e o WebView2 Runtime. Defina `GSTREAMER_1_0_ROOT_MSVC_X86_64` com o caminho da instalação do GStreamer.

```powershell
$gst = $env:GSTREAMER_1_0_ROOT_MSVC_X86_64
$env:PATH = "$gst\bin;$env:PATH"
$env:PKG_CONFIG_PATH = "$gst\lib\pkgconfig"
cargo run --locked -p papo-desktop
```

Para gerar o instalador, instale o Inno Setup 6 e execute `./scripts/papo-desktop-windows.ps1`.

</details>

<details>
<summary><strong>Android (arm64-v8a) e FCM opcional</strong></summary>

Defina `JAVA_HOME` com o caminho do JDK 21 e `ANDROID_HOME` com o caminho do SDK do Android. Instale as plataformas 37.0 e 37.2 do SDK, o Build Tools 37.0.0, o NDK 30.0.16248370, o `pkg-config` e a libclang. Extraia o [SDK do GStreamer para Android usado na CI](.github/actions/provision-gstreamer-android/action.yml) e aponte `GSTREAMER_ROOT_ANDROID` para o diretório que contém `arm64/`.

```bash
rustup target add aarch64-linux-android
cargo install cargo-ndk --locked --version 4.1.2
scripts/android-compose.sh --arm64
```

Acrescente `--run` para instalar e abrir o APK de depuração em um aparelho ARM64 conectado.

**Push opcional via Firebase.** Defina `PAPO_FIREBASE_API_KEY`, `PAPO_FIREBASE_PROJECT_ID` e `PAPO_FIREBASE_SENDER_ID` em variáveis de ambiente ou em `~/.gradle/gradle.properties`. Use `PAPO_COMPOSE_FIREBASE_APP_ID` para depuração e `PAPO_FIREBASE_APP_ID` para a versão de distribuição. O backend e o relay, se houver, precisam aceitar [mensagens só com dados no Android](https://github.com/Papo-Chat/papo-backend/pull/66). Sem Firebase, o app usa a conexão em tempo real e as verificações periódicas do WorkManager.

</details>

---

<div align="center">

Licenciado sob [AGPL-3.0-or-later](LICENSE) · Servidor auto-hospedado em [Papo-Chat/papo-backend](https://github.com/Papo-Chat/papo-backend)

</div>
