<div align="center">

<img src="assets/icon.png" alt="Papo V2" width="76" />

# Papo V2

### Chat não precisa carregar um navegador inteiro.

Uma alternativa rápida, altamente personalizável e auto-hospedada ao Discord — compilada nativamente para **Linux, Windows, macOS e Android** sobre um único SDK em Rust. **Sem Electron.**

[English](README.md) · **Português (pt-BR)**

[Desktop](#desktop-sem-peso-morto) · [Chamadas e Desfoque IA](#chamadas-em-tempo-real-desfoque-de-câmera-sem-nuvem) · [Mídia e Privacidade](#estúdio-de-mídia-integrado-e-anonimizador-estrito) · [Plataformas](#quatro-plataformas-um-núcleo-em-rust) · [V1 → V2](#da-v1-para-a-v2) · [Compilar](#compilando-do-código-fonte)

<br />

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/hero-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/hero-light.webp" />
  <img src="assets/screenshots/hero-dark.webp" alt="Papo V2 no Desktop e no Android" width="100%" />
</picture>

</div>

---

## Feito como um app nativo, porque é um

A maioria dos clientes de chat modernos empacota um Chromium inteiro em cada janela e trata o acabamento visual como detalhe secundário. O **Papo V2** faz a aposta oposta: um único núcleo compartilhado em Rust impulsionando **interfaces nativas aceleradas por GPU** em cada plataforma, conectado a servidores auto-hospedados do [Papo](https://github.com/Papo-Chat/papo-backend).

| | Desktop | Android |
| :--- | :--- | :--- |
| **UI e Renderização** | Rust + [Rune](https://github.com/anomalyco/rune) (`wgpu` / Vulkan, DirectComposition, Metal) | Kotlin + Jetpack Compose (shaders `AGSL` e fallback com Haze) |
| **Motor Compartilhado** | `crates/sdk/` + `crates/papo-call/` (Rust direto) | `crates/sdk/` via UniFFI (`libpapo_sdk_android.so`) |
| **Chamadas e Mídia** | WebRTC + GStreamer, captura nativa de tela, players embutidos | WebRTC + GStreamer, `MediaProjection`, players Media3 / WebView |
| **IA de Câmera** | Desfoque e fundos locais com `bgmatte` + `rten` | Mesmo modelo local `bgmatte` + `rten`, zero envio à nuvem |
| **Mídia e Privacidade** | Anonimizador por lista de permissão, recorte, corte sem perdas e compressor de vídeo | Mesmo pipeline Rust compartilhado e editores em tela cheia |
| **Sistema Visual** | 4 temas · Liquid Glass `0–100%` · disco OKLCH · 16 presets + granulação | Paridade 1-para-1 em temas, vidro, presets, granulação e tipografia |

---

## Desktop sem peso morto

Do `OLED` preto puro ao `Liquid Glass` translúcido, cada superfície no Linux, Windows e macOS é renderizada diretamente na GPU — com galerias de fotos agrupadas, players embutidos do YouTube e embeds do X/Twitter, palco de chamada dentro do chat, disco de cores OKLCH e seletor flutuante de emojis/GIFs/figurinhas em vidro.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/desktop-montage-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/desktop-montage-light.webp" />
  <img src="assets/screenshots/desktop-montage-dark.webp" alt="Vitrine do Papo V2 Desktop: chat principal, palco de chamada no chat, disco de cores OKLCH, desfoque de fundo com IA e seletor em Liquid Glass" width="100%" />
</picture>

---

## Android tratado como primeira classe

Nada de app complementar capado. O cliente em Jetpack Compose fala com o mesmo SDK Rust via UniFFI e entrega paridade visual e funcional completa: barras em Liquid Glass, personalização de cores em OKLCH, mídia agrupada, embeds embutidos, chamadas com Segurar para falar e Picture-in-Picture do sistema.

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

#### Quatro Temas em Configurações de Aparência (`OLED` · `Graphite` · `Light` · `Soft light`)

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

## Chamadas em tempo real, desfoque de câmera sem nuvem

Canais de voz, câmeras de vídeo e compartilhamento de tela rodam em um pipeline compartilhado de **WebRTC + GStreamer** com push-to-talk, cancelamento de eco, supressão de ruído, volume por pessoa e quatro modos fluidos de visualização: palco completo, overlay de vídeo no chat, Picture-in-Picture e pílula compacta de voz.

E melhor ainda: **o desfoque e a troca de fundo da câmera rodam 100% localmente** via `bgmatte` + `rten` dentro do núcleo Rust compartilhado — com desfoque ajustável (`0–100%`), fundos integrados (`Hills`, `Dusk`) ou suas próprias imagens locais de até 8 MB.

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

## Estúdio de mídia integrado e anonimizador estrito

Antes de um único byte sair do seu dispositivo, o Papo V2 permite recortar imagens, cortar trechos de áudio e vídeo, comprimir clipes pesados até um teto exato de tamanho, marcar spoilers e remover todos os metadados ocultos sob um nome aleatório — tudo sobre o mesmo pipeline de mídia em Rust no **Desktop e no Android**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/media-editor-dark.webp" />
  <source media="(prefers-color-scheme: light)" srcset="assets/screenshots/media-editor-light.webp" />
  <img src="assets/screenshots/media-editor-dark.webp" alt="Editores de anexo integrados do Papo V2: recorte e anonimização de imagem, corte em tira de quadros e compressor de vídeo Ajustar ao tamanho, e corte de áudio por forma de onda sem perdas" width="100%" />
</picture>

- **Anonimizador fail-closed por lista de permissão** — Em vez de listas negras frágeis de EXIF, o SDK em Rust reescreve os contêineres mantendo apenas o estritamente necessário e verifica cada byte do resultado (recusando com segurança formatos que não consegue limpar, como HEIC, TIFF ou RAW). Copia pixels, perfis de cor, quadros de animação e fluxos de áudio/vídeo **sem recodificar** em `JPEG`, `PNG`, `GIF`, `WebP`, `Ogg` (Opus/Vorbis/FLAC), `WAV`, `FLAC`, `MP3`, `MP4`/`MOV`/`M4A` e `Matroska`/`WebM`, sempre com um nome aleatório de 15 caracteres. Ative por anexo ou por padrão em *Privacidade e segurança*.
- **Recorte e rotação de imagens** — Enquadramento não destrutivo (`Original`, `Livre` e `Quadrado`) com zoom, rotação de 90° e desfoque de spoiler — o mesmo editor usado em avatares, banners `3:1`, ícones de servidor e emojis animados.
- **Corte de áudio sem perdas alinhado a quadros** — Editor interativo por forma de onda que corta entre quadros reais do codec sem recodificar (`Ogg Opus`, `WAV`, `FLAC` e `M4A`), garantindo que o trecho reproduzido seja exatamente o arquivo enviado.
- **Corte e compressão inteligente de vídeo** — O corte por tira de quadros começa com um **corte instantâneo sem perdas em keyframe**, ou permite ativar corte exato e compressão com orçamento de bitrate: `Original`, `Compactar mantendo a qualidade` (só aplicado se economizar ≥ 20%), `Compactar em arquivo menor` (limita a 30 fps primeiro e ajusta conforme necessário) ou `Ajustar ao tamanho` (defina um teto exato em MB com estimativa em tempo real antes de exportar, consentimento explícito antes de reduzir resolução e recusa segura em vez de corromper vídeos 10-bit/HDR).

---

## Quatro plataformas, um núcleo em Rust

```mermaid
flowchart TD
    BE["papo-backend — Servidor auto-hospedado"]

    subgraph RUST["Núcleo Rust Compartilhado"]
        API["crates/sdk/api — REST / Gateway"]
        CORE["crates/sdk/core — Sync, Cache, IA Câmera"]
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

| Plataforma | Arquitetura | Empacotamento |
| :--- | :--- | :--- |
| **Linux** | `x86_64` | Flatpak (`.flatpak`, com WPE WebKit embutido e GStreamer do Freedesktop e aviso de atualização) · Arch AUR (`papo-bin`) |
| **Windows** | `x86_64` (Win 10 22H2 / Win 11) | Instalador `.exe` por usuário (sem admin, GStreamer incluso, usa WebView2) |
| **macOS** | Universal (`arm64` + `x86_64`, macOS 14+) | `.dmg` universal (Apple silicon e Intel, Chaves, ScreenCaptureKit, aviso de atualização) |
| **Android** | `arm64-v8a` | `.apk` assinado em [GitHub Releases](https://github.com/chriexpe/papo-frontend/releases) |

> No Linux, distribuímos intencionalmente via **Flatpak** e **AUR** em vez de `.deb`/`.rpm`/AppImage porque a maioria das distros traz versões mais antigas de GStreamer, cancelamento de eco e WPE WebKit do que o Papo V2 exige.

---

## Da V1 para a V2

O Papo nasceu como um cliente desktop experimental em `egui` acompanhado de um primeiro app Android. Embora a V1 tenha provado que um cliente de chat auto-hospedado não precisava de Electron, escalar mídia rica, chamadas com vídeo e tela, shaders de vidro em GPU e paridade entre sistemas exigia uma base mais sólida.

O **Papo V2** é essa virada construída do zero:
- **Aposentadoria do `egui`** — O cliente desktop legado em `egui` foi aposentado; seu código final segue preservado na tag [`egui-final`](https://github.com/chriexpe/papo-frontend/tree/egui-final) para quem voltar buscando a versão anterior.
- **Um único SDK em Rust** — Sincronização, contas, cache, agrupamento de timeline, cliente REST/Gateway, chamadas WebRTC e segmentação de câmera com IA local agora existem uma só vez em Rust (`crates/sdk/` e `crates/papo-call/`).
- **Duas interfaces nativas idiomáticas** — O desktop foi reescrito do zero em Rust + Rune para Linux, Windows e macOS, enquanto o Android evoluiu para um cliente completo em Kotlin + Jetpack Compose com a mesma linguagem visual, temas, Liquid Glass e recursos de chamada.

---

## Compilando do código-fonte

Requer **Rust 1.99+**.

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

Empacotamento: [Instruções para compilar o Flatpak](packaging/flatpak/README.md) · `scripts/papo-desktop-arch.sh`

</details>

<details>
<summary><strong>macOS (Apple silicon e Intel)</strong></summary>

```bash
brew install gstreamer pkgconf
cargo run --locked -p papo-desktop

# .dmg universal
bash scripts/papo-desktop-macos.sh
```

</details>

<details>
<summary><strong>Windows (x64)</strong></summary>

Instale Rust MSVC, Visual Studio Build Tools (C++ e SDK do Windows), GStreamer MSVC `x64` (runtime e dev) e o WebView2 Runtime:

```powershell
$gst = $env:GSTREAMER_1_0_ROOT_MSVC_X86_64
$env:PATH = "$gst\bin;$env:PATH"
$env:PKG_CONFIG_PATH = "$gst\lib\pkgconfig"
cargo run --locked -p papo-desktop
```

Instalador local (requer Inno Setup 6): `./scripts/papo-desktop-windows.ps1`

</details>

<details>
<summary><strong>Android (arm64-v8a) e FCM opcional</strong></summary>

```bash
rustup target add aarch64-linux-android
cargo install cargo-ndk --locked
scripts/android-compose.sh --arm64 --run
```

Para notificações push via FCM, informe `PAPO_FIREBASE_APP_ID`, `PAPO_FIREBASE_API_KEY`, `PAPO_FIREBASE_PROJECT_ID` e `PAPO_FIREBASE_SENDER_ID` em variáveis de ambiente ou em `~/.gradle/gradle.properties`. A versão de depuração usa `PAPO_COMPOSE_FIREBASE_APP_ID` para seu próprio ID. É preciso um backend com [push só com dados no Android](https://github.com/Papo-Chat/papo-backend/pull/66) e um relay que mantenha esse formato ou o envio direto pelo FCM. A conta selecionada em cada servidor recebe o push. Sem Firebase, o app usa a conexão em tempo real e as verificações periódicas do WorkManager.

</details>

---

<div align="center">

Licenciado sob [AGPL-3.0-or-later](LICENSE) · Servidor auto-hospedado em [Papo-Chat/papo-backend](https://github.com/Papo-Chat/papo-backend)

</div>
