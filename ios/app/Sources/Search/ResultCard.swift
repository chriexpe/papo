//! One message that a search found: who wrote it, where and when, how it begins, and what else it has. A
//! tap goes there, and a hold offers what can be done with it from here.

import PapoFFI
import PapoModel
import SwiftUI

struct ResultCard: View {
    let hit: SearchHit
    let account: OpenAccount
    let actions: MessageActions
    let open: () -> Void

    @Environment(AppModel.self) private var model

    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        let message = account.message(of: hit)
        let author = account.people.author(of: message)
        let name = author.name ?? hit.authorName ?? author.shownName
        let menu = MessageMenu(
            row: message,
            names: account.people.names(
                of: message.text.mentioned, nobody: String(localized: "@unknown")),
            account: account, actions: actions, mayOnlyBeCopied: true)
        Button(action: open) {
            HStack(alignment: .top, spacing: 10) {
                Tile(name: name, size: 36, picture: author.picture, account: account)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .fontWeight(.semibold)
                        .foregroundStyle(author.colour.map(Color.init(chosen:)) ?? .primary)
                        .lineLimit(1)
                    Text(verbatim: place(of: message))
                        .font(.caption)
                        .foregroundStyle(Color.papoMuted)
                    words(of: message).lineLimit(4).padding(.top, 2)
                    if hit.extent == .whole, message.hasContents {
                        ResultContents(message: message, account: account, reader: actions.cards)
                            .padding(.top, 4)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Color.papoTile, in: shape)
            .contentShape([.interaction, .contextMenuPreview], shape)
        }
        .buttonStyle(.plain)
        .contextMenu { MessageMenuItems(menu: menu).tint(.primary) }
        .accessibilityHint("Goes to the message in the conversation")
        .accessibilityActions { MessageSpokenActions(menu: menu) }
        .accessibilityIdentifier("search-result")
    }

    private func place(of message: MessageRow) -> String {
        [hit.channelName.map { "#\($0)" }, message.sentAt?.formatted(.messageDay)]
            .compactMap(\.self).joined(separator: " · ")
    }

    @ViewBuilder private func words(of message: MessageRow) -> some View {
        if message.hasWords(beside: model.settings.cardLinks),
            let words = message.snippet?.words(among: account.people)
        {
            Text(verbatim: words)
        } else if !message.hasContents {
            // What it has instead may still be on its way. Its line is kept for the reason why not.
            Text("Open the message to see what is in it.")
                .foregroundStyle(Color.papoMuted)
                .opacity(hit.extent == .words ? 0 : 1)
        }
    }
}

extension MessageRow {
    /// Whether there are words to show, when links with a card are drawn like this.
    fileprivate func hasWords(beside links: CardLinks) -> Bool {
        !hidesText && !text[links].blocks.isEmpty
    }

    fileprivate var hasContents: Bool { !attachments.isEmpty || !previews.isEmpty }
}
