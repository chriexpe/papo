//! One message: who, when, what, and what became of it. Its parts have files of their own.

import PapoFFI
import PapoModel
import SwiftUI

struct MessageRowView: View {
    /// Between the messages of two people, in the row of the lower one.
    static let gapAboveGroup: CGFloat = 14

    let row: MessageRow
    let continuesGroup: Bool
    let account: OpenAccount
    /// Nil where the message shows by itself: without what can be done with it, what became of it,
    /// and what others made of it.
    let actions: MessageActions?
    /// Whether the heading says on which day it was sent. In a conversation a line between the days
    /// does.
    var showsDay = false

    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        let author = account.people.author(of: row)
        let names = account.people.names(
            of: row.text.mentioned, nobody: String(localized: "@unknown"))
        let menu = actions.map {
            MessageMenu(row: row, names: names, account: account, actions: $0)
        }
        let highlight = actions == nil ? nil : row.highlight
        HStack(alignment: .top, spacing: 12) {
            if continuesGroup {
                Color.clear.frame(width: 44, height: 1)
            } else {
                Tile(name: author.shownName, size: 44, picture: author.picture, account: account)
                    .leading(to: author.personId, open: actions?.openPerson)
            }
            VStack(alignment: .leading, spacing: 4) {
                if !continuesGroup { heading(author, menu) }
                parts(names)
                if let menu { aftermath(menu) }
            }
        }
        .modifier(GoingAway(isGoing: row.deletion == .underWay))
        .padding(.horizontal, 12)
        .padding(.vertical, highlight == nil ? 1 : 6)
        .accessibilityActions { if let menu { MessageSpokenActions(menu: menu) } }
        .peopleInText(open: actions?.openPerson)
        .environment(\.messageId, row.lastingId)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlight?.colour ?? .clear, in: shape)
        .padding(.horizontal, 4)
        .padding(.top, continuesGroup || actions == nil ? 0 : Self.gapAboveGroup)
    }

    private func heading(_ author: MessageAuthor, _ menu: MessageMenu?) -> some View {
        HStack(spacing: 8) {
            MessageHeading(
                author: author, sentAt: row.sentAt, isEdited: row.isEdited, showsDay: showsDay,
                openPerson: actions?.openPerson)
            if let menu, !menu.groups.isEmpty { MessageMenuButton(menu: menu) }
        }
    }

    @ViewBuilder private func parts(_ names: MentionNames) -> some View {
        if let reply = row.reply {
            ReplyBox(reply: reply, people: account.people, open: actions?.openOriginal)
        }
        if !row.hidesText, !row.text.blocks.isEmpty {
            MessageTextView(
                text: row.text, names: names, account: account, leadsToPeople: actions != nil)
        }
        if continuesGroup, row.isEdited {
            EditedLine(sentAt: row.sentAt)
        }
        MessageFilesView(row: row, account: account)
        ForEach(row.previews) { preview in
            LinkPreviewView(preview: preview, account: account, reader: actions?.cards)
        }
    }

    @ViewBuilder private func aftermath(_ menu: MessageMenu) -> some View {
        if !row.reactions.isEmpty {
            ReactionChips(row: row, account: account, actions: menu.actions.reactions)
        }
        if let state = row.sendState {
            SendStateLine(state: state, resending: row.resending) {
                MessageMenuItems(menu: menu)
            }
        }
        if let change = row.pending {
            if row.deletion == .failed {
                changeFailed(
                    change, "Couldn’t delete the message.", dismissal: "Dismiss", menu.actions)
            } else if row.edit == .failed {
                changeFailed(
                    change, "Couldn’t save your edit.", dismissal: "Discard edit", menu.actions)
            }
        }
    }

    private func changeFailed(
        _ change: FfiOperation, _ problem: LocalizedStringKey, dismissal: LocalizedStringKey,
        _ actions: MessageActions
    ) -> some View {
        ChangeFailedLine(
            problem: problem, tryAgain: { actions.changeAgain(change) },
            dismissal: dismissal, dismiss: { actions.discard(change) })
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
