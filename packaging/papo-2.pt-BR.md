# Papo 2.0.0 · Instalação e limitações conhecidas

[English](papo-2.md) · [Baixar o Papo 2.0.0](https://github.com/chriexpe/papo-frontend/releases/tag/v2.0.0) · [Ver a interface](../README.pt-BR.md)

O Papo se conecta a [servidores Papo hospedados pela própria comunidade](https://github.com/Papo-Chat/papo-backend). Tenha em mãos o endereço do seu servidor e os dados de acesso à sua conta.

## Instalação

Baixe o pacote para o seu aparelho e o arquivo `.sha256` correspondente. Compare o SHA-256 do pacote com o valor nesse arquivo. Se forem diferentes, interrompa a instalação e baixe o pacote novamente.

### Android 12 ou mais recente · ARM64

Abra o APK assinado `Papo-2.0.0-android-arm64.apk` no celular. O Android pode pedir autorização para instalar aplicativos a partir do navegador ou gerenciador de arquivos que abriu o APK. Permita as notificações se quiser receber avisos de mensagens.

### Windows 10 22H2 ou Windows 11 · x64

Execute `Papo-2.0.0-windows-x86_64.exe`. O instalador não tem assinatura digital, então o Windows pode avisar que o fornecedor é desconhecido. A instalação vale só para a sua conta e dispensa acesso de administrador. Os players incorporados precisam do Microsoft Edge WebView2 Runtime.

O instalador inclui o GStreamer 1.28.9. Essa versão não tem as [correções de segurança da versão 1.28.10](https://gstreamer.freedesktop.org/security/) para o processamento de MP4 e H.264. Evite abrir mídias de fontes desconhecidas.

### macOS 14 Sonoma ou mais recente · Apple silicon e Intel

Abra `Papo-2.0.0-macos-universal.dmg` e arraste o Papo para Aplicativos. O app tem assinatura local e não é notarizado pela Apple. Se o macOS bloquear a primeira abertura, confira o download e acesse **Ajustes do Sistema → Privacidade e Segurança**. Na seção do Papo, escolha **Abrir Mesmo Assim**.

- O macOS pode pedir acesso às Chaves para usar os dados de acesso salvos.
- Para compartilhar a tela, permita a gravação da tela. O macOS pode pedir essa permissão novamente após uma atualização.
- Se o Papo não abrir ao iniciar a sessão, confira **Ajustes do Sistema → Geral → Itens de Início**.

### Linux · x86_64

O **Flatpak** funciona em diferentes distribuições. Abra o pacote na central de programas ou rode o comando abaixo na pasta do download.

```sh
flatpak install --user ./Papo-2.0.0-linux-x86_64.flatpak
```

No **Arch Linux**, use o `PKGBUILD` e o arquivo `papo-2.0.0-x86_64.tar.zst` desta versão para gerar o pacote `papo-bin`. Confira o conteúdo do `PKGBUILD` e rode `makepkg -si` na pasta que contém os dois arquivos.

## Notificações no Android

Confira a permissão de notificações no Android e as configurações de notificações da sua conta no Papo. O Firebase Cloud Messaging envia notificações push para a conta selecionada em cada servidor. As outras contas e os aparelhos sem push dependem da conexão em tempo real e de verificações periódicas, que o Android pode adiar.

Quem administra o servidor precisa configurar o Firebase e ter suporte a [mensagens só com dados no Android](https://github.com/Papo-Chat/papo-backend/pull/66). Se houver um relay, ele deve encaminhar os dados sem acrescentar uma notificação. O Papo confere a mensagem e as configurações da conta antes de exibir o aviso.

## Limitações conhecidas

- **Mensagens.** A caixa de notificações só está disponível no Android. Dá para copiar o link de uma prévia, mas ainda não há links diretos para mensagens e imagens. As mensagens de voz tocam como arquivos de áudio em velocidade normal. Emojis personalizados excluídos podem continuar no seletor até a reconexão.
- **Busca.** Use `has:file` para encontrar anexos. Ainda não há filtros separados para `has:image` e `has:video`, nem busca em todas as mensagens diretas de uma pessoa de uma só vez. A busca não destaca as palavras encontradas. Enquanto houver mais resultados, a contagem inclui apenas os já carregados.
- **Mídia.** As prévias de imagens dependem dos metadados enviados pelo servidor. As capas de vídeos externos não mostram a duração. O Vimeo abre no navegador. No macOS, os controles de vidro sobre o vídeo em reprodução aplicam uma tonalidade sem desfoque.
- **Pessoas e chamadas.** A lista de membros agrupa as pessoas por status online ou offline. O cargo mais antigo com cor define a cor do nome. As chamadas ficam nos canais de voz e não estão disponíveis nas mensagens diretas. Não dá para ver a duração da chamada nem se outra pessoa desligou o som. Em sistemas com placa de vídeo AMD, o Papo usa o processador para codificar o vídeo da câmera e da tela.

Ao [relatar um problema](https://github.com/chriexpe/papo-frontend/issues), informe a plataforma, a versão do Papo e os passos para reproduzi-lo. Omita mensagens privadas, endereços de servidores e dados de acesso.
