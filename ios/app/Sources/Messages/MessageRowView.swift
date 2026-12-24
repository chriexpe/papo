//! One message: who, when, what, and what became of it. Its parts have files of their own.

import PapoFFI
import PapoModel
import SwiftUI

struct MessageRowView: View {
    let row: MessageRow
    let continuesGroup: Bool
    let account: OpenAccount
    let actions: MessageActions

    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        let author = account.people.author(of: row)
        let names = account.people.names(
            of: row.text.mentioned, nobody: String(localized: "@unknown"))
        HStack(alignment: .top, spacing: 12) {
            if continuesGroup {
                Color.clear.frame(width: 44, height: 1)
            } else {
                Tile(name: author.shownName, size: 44, picture: author.picture, account: account)
            }
            VStack(alignment: .leading, spacing: 4) {
                if !continuesGroup {
                    MessageHeading(author: author, sentAt: row.sentAt, isEdited: row.isEdited)
                }
                parts(names)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, row.highlight == nil ? 1 : 6)
        .background(row.highlight?.colour ?? .papoContent, in: shape)
        .contentShape(WholeLine())
        .contentShape(.contextMenuPreview, shape)
        // On the message, not on its line: iOS shrinks what is almost as wide as the screen, and
        // iOS 26 puts a smaller part of a view back in the middle of that view.
        .contextMenu { menu(names).tint(.primary) }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(row.highlight?.colour ?? .clear, in: shape)
        .padding(.horizontal, 4)
        .padding(.top, continuesGroup ? 0 : 14)
    }

    @ViewBuilder private func parts(_ names: MentionNames) -> some View {
        if let reply = row.reply {
            ReplyBox(reply: reply, people: account.people, open: actions.openOriginal)
        }
        if !row.hidesText, !row.text.blocks.isEmpty {
            MessageTextView(text: row.text, names: names, account: account)
        }
        if continuesGroup, row.isEdited {
            EditedLine(sentAt: row.sentAt)
        }
        // Some attachments have no ID, and their order never changes.
        ForEach(Array(row.attachments.enumerated()), id: \.offset) { _, attachment in
            AttachmentView(attachment: attachment, account: account)
        }
        ForEach(row.previews) { preview in
            LinkPreviewView(preview: preview, account: account)
        }
        if !row.reactions.isEmpty {
            ReactionChips(reactions: row.reactions, account: account)
        }
        if let state = row.sendState {
            SendStateLine(state: state, resending: row.pending?.resending) { menu(names) }
        }
    }

    /// The message itself, once it did not go. `pending` may also be an edit or a deletion.
    private var unsent: FfiOperation? {
        row.sendState?.needsDecision == true ? row.pending : nil
    }

    @ViewBuilder private func menu(_ names: MentionNames) -> some View {
        if let unsent, unsent.resending != nil {
            Button {
                actions.sendAgain(unsent)
            } label: {
                Label("Retry", image: "rotate")
            }
        }
        if !row.blocks.isEmpty {
            Button {
                UIPasteboard.general.string = MessageText.copied(row.blocks, names)
            } label: {
                Label("Copy text", image: "copy")
            }
        }
        if let unsent {
            Section {
                Button(role: .destructive) {
                    actions.discard(unsent)
                } label: {
                    Label("Discard", image: "trash")
                }
            }
        }
    }
}

extension MessageAuthor {
    var shownName: String { name ?? String(localized: "Someone") }
}

extension MessageRow.Highlight {
    fileprivate var colour: Color {
        switch self {
        case .mention: .papoMention
        case .everyone: .papoEveryone
        case .reply: .papoReply
        }
    }
}

/// Where a message can be held: also beside it, up to the end of its line.
private nonisolated struct WholeLine: Shape {
    func path(in message: CGRect) -> Path {
        let widerThanAnyScreen: CGFloat = 2000
        return Path(
            CGRect(
                x: message.minX, y: message.minY, width: widerThanAnyScreen, height: message.height)
        )
    }
}
