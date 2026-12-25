//! One message: who, when, what, and what became of it. Its parts have files of their own.

import PapoFFI
import PapoModel
import SwiftUI

struct MessageRowView: View {
    let row: MessageRow
    /// Whether it follows a message of the same person, whose name then stands for both.
    let continuesGroup: Bool
    let account: OpenAccount
    /// Nil where the message shows by itself: without what can be done with it, what became of it,
    /// and what others made of it.
    let actions: MessageActions?
    /// Whether the heading says on which day it was sent. In a conversation a line between the days
    /// does.
    var showsDay = false

    @Environment(AppModel.self) private var model

    var body: some View {
        let author = account.people.author(of: row)
        let names = account.people.names(
            of: row.text.mentioned, nobody: String(localized: "@unknown"))
        let menu = actions.map {
            MessageMenu(row: row, names: names, account: account, actions: $0)
        }
        MessageRowShape(
            continuesGroup: continuesGroup, highlight: actions == nil ? nil : row.highlight,
            isAlone: actions == nil
        ) {
            Tile(name: author.shownName, size: 44, picture: author.picture, account: account)
                .leading(to: author.personId, open: actions?.openPerson)
        } words: {
            if !continuesGroup {
                MessageHeading(
                    author: author, sentAt: row.sentAt, isEdited: row.isEdited,
                    showsDay: showsDay, openPerson: actions?.openPerson)
            }
            parts(names)
            if let menu { aftermath(menu) }
        }
        .modifier(GoingAway(isGoing: row.deletion == .underWay))
        .accessibilityActions { if let menu { MessageSpokenActions(menu: menu) } }
        .peopleInText(open: actions?.openPerson) { model.openLink($0, of: account.id) }
        .environment(\.messageId, row.lastingId)
    }

    @ViewBuilder private func parts(_ names: MentionNames) -> some View {
        if let reply = row.reply {
            ReplyBox(reply: reply, people: account.people, open: actions?.openOriginal)
        }
        let text = row.text[model.settings.cardLinks]
        if !row.hidesText, !text.blocks.isEmpty {
            MessageTextView(
                text: text, names: names, account: account, leadsToPeople: actions != nil)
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
