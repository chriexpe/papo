## Before upgrading to Papo 2 / Antes de atualizar para o Papo 2

**Save drafts and finish sending pending messages before you upgrade.** Papo 2 starts with a new local profile. Add your servers and sign in again. Saved sessions, preferences, drafts and pending sends from 0.9.0 do not carry over. Papo 2 leaves the previous client’s files in place. Messages already on your servers remain there.

**Salve os rascunhos e termine de enviar as mensagens pendentes antes de atualizar.** O Papo 2 começa com um novo perfil local. Adicione seus servidores e entre novamente. Sessões salvas, preferências, rascunhos e envios pendentes da versão 0.9.0 não são transferidos. O Papo 2 mantém os arquivos da versão anterior no aparelho. As mensagens já enviadas continuam nos servidores.

## Android notifications / Notificações no Android

Allow notifications in Settings. Push uses Firebase for the selected account on each server. Server operators need Android data-only support ([backend #66](https://github.com/Papo-Chat/papo-backend/pull/66)) and a compatible push configuration. A relay must preserve data-only delivery. Other accounts and devices without push rely on the live connection and periodic checks, which Android can delay.

Permita as notificações nas configurações. O push usa o Firebase para a conta selecionada em cada servidor. Os administradores precisam de suporte a mensagens só com dados no Android ([backend #66](https://github.com/Papo-Chat/papo-backend/pull/66)) e de uma configuração de push compatível. Se houver um relay, ele deve encaminhar apenas os dados, sem acrescentar uma notificação. As outras contas e os aparelhos sem push usam a conexão em tempo real e verificações periódicas, que o Android pode adiar.

## Installing on Windows / Instalando no Windows

**Windows 10 22H2 and Windows 11, x64.** Download `Papo-<version>-windows-x86_64.exe` from this release. The installer is unsigned, so Windows may warn that the publisher is unknown. Check the file against its accompanying `.sha256` before opening it. It installs for your account without administrator access. GStreamer is included. Embedded players require the Microsoft Edge WebView2 Runtime. When Papo offers an update, download it and choose **Open installer**.

**Windows 10 22H2 e Windows 11, x64.** Baixe `Papo-<versão>-windows-x86_64.exe` nesta página. O instalador não tem assinatura digital, então o Windows pode avisar que o fornecedor é desconhecido. Confira o arquivo com o `.sha256` correspondente antes de abri-lo. A instalação vale só para a sua conta e dispensa permissão de administrador. O GStreamer já vem incluído. Os players incorporados precisam do Microsoft Edge WebView2 Runtime. Quando o Papo oferecer uma atualização, baixe-a e escolha **Abrir o instalador**.

## Installing on Linux / Instalando no Linux

- **Flatpak**, for every distribution: download `Papo-<version>-linux-x86_64.flatpak` and open it with your software center, or run `flatpak install --user Papo-<version>-linux-x86_64.flatpak`. This build tells you when a new version is out.
- **Arch Linux**: the AUR package `papo-bin`.
- There are no `.deb`, `.rpm` or AppImage packages: Ubuntu, Fedora and other distributions lack parts Papo needs (players, call echo cancellation, video encoding) at the versions it needs, so they use the Flatpak, which brings them.

- **Flatpak**, para qualquer distribuição: baixe `Papo-<versão>-linux-x86_64.flatpak` e abra na sua central de programas, ou rode `flatpak install --user Papo-<versão>-linux-x86_64.flatpak`. Esta versão avisa quando sai uma nova.
- **Arch Linux**: o pacote do AUR `papo-bin`.
- Não há pacotes `.deb`, `.rpm` nem AppImage: o Ubuntu, o Fedora e outras distribuições não têm, nas versões necessárias, partes de que o Papo precisa (players, cancelamento de eco nas chamadas, codificação de vídeo); nelas, use o Flatpak, que as traz.

## Installing on macOS / Instalando no macOS

- Download `Papo-<version>-macos-universal.dmg`, open it and drag Papo into Applications. It runs on Macs with Apple silicon or Intel, on macOS 14 Sonoma or later. This build tells you when a new version is out.
- Papo isn't signed by Apple, so the first time you open it macOS refuses ("Papo" Not Opened). Choose Done, open System Settings › Privacy & Security, scroll to the line about Papo, choose Open Anyway and confirm. Do this once for each new version.
- After an update, macOS may ask again whether Papo can use your sign-in in the keychain: choose Always Allow.
- To share your screen in a call, macOS may ask you to let Papo record the screen, and ask again after an update.
- Start at login may not take, or may wait for you to allow it in System Settings › General › Login Items.

- Baixe `Papo-<versão>-macos-universal.dmg`, abra e arraste o Papo para Aplicativos. Ele funciona em Macs com Apple silicon ou Intel, no macOS 14 Sonoma ou mais novo. Esta versão avisa quando sai uma nova.
- O Papo não é assinado pela Apple, então na primeira vez que você o abrir o macOS recusa ("Papo" Não Aberto). Escolha OK, abra Ajustes do Sistema › Privacidade e Segurança, role até a linha sobre o Papo, escolha Abrir Mesmo Assim e confirme. Faça isso uma vez a cada nova versão.
- Depois de uma atualização, o macOS pode perguntar de novo se o Papo pode usar seu login nas chaves: escolha Sempre Permitir.
- Para compartilhar a tela numa chamada, o macOS pode pedir que você deixe o Papo gravar a tela, e pedir de novo depois de uma atualização.
- Iniciar ao entrar pode não pegar, ou esperar que você o permita em Ajustes do Sistema › Geral › Itens de Início.

## Known limitations / Limitações conhecidas

Messages and conversations
- The notifications inbox is available on Android only.
- "Copy message link" and a picture's "Copy link" aren't available.
- Voice messages show as audio files, without a speed control.
- A custom emoji deleted on the server disappears from the picker only after Papo reconnects.

Search
- Search results don’t highlight the words you searched for. While more results are available, the count covers only those already loaded.
- `has:image` and `has:video` aren't available (`has:file` finds any attachment), and you can't search all of one person's direct messages at once.

Links and players
- Image previews depend on the media information supplied by the server.
- Video posters from other sites don't show the video's length.
- Vimeo videos open in the browser.
- On macOS, the glass bars over a playing video tint it instead of blurring it.

People and calls
- The members list shows people online and offline, not grouped by role, and a name takes the colour of its oldest coloured role.
- There are no calls in direct messages.
- You can't see when someone else turned their sound off, or how long a call has been going.
- On AMD graphics, camera and screen video are encoded by the processor, not the graphics card.

Mensagens e conversas
- A caixa de notificações está disponível apenas no Android.
- "Copiar link da mensagem" e o "Copiar link" de uma imagem não estão disponíveis.
- Mensagens de voz aparecem como arquivos de áudio, sem controle de velocidade.
- Um emoji próprio apagado no servidor some do seletor só depois que o Papo reconecta.

Busca
- A busca não destaca as palavras pesquisadas. Enquanto houver mais resultados, a contagem inclui apenas os que já foram carregados.
- `has:image` e `has:video` não estão disponíveis (`has:file` encontra qualquer anexo), e não dá para buscar em todas as mensagens diretas de uma pessoa de uma vez.

Links e players
- A prévia de imagens depende dos dados de mídia enviados pelo servidor.
- As capas de vídeos de outros sites não mostram a duração.
- Vídeos do Vimeo abrem no navegador.
- No macOS, as barras de vidro sobre um vídeo tocando o tingem em vez de desfocá-lo.

Pessoas e chamadas
- A lista de membros mostra quem está online e offline, sem grupos por cargo, e um nome fica com a cor do seu cargo colorido mais antigo.
- Não há chamadas em mensagens diretas.
- Não dá para ver quando outra pessoa desligou o som, nem há quanto tempo a chamada está rolando.
- Em placas AMD, o vídeo da câmera e da tela é codificado pelo processador, não pela placa de vídeo.
