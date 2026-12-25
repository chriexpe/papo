//! What Activity does with the notifications. A failure goes to the pill at the top: the row or the
//! menu that asked may be gone by then.

import PapoModel
import SwiftUI

extension AppModel {
    var activity: ActivityList { ActivityList(accounts: accounts, open: open, direct: direct) }

    /// Opens the conversation at its message. The person has read the notification with that, so
    /// nothing is said when the server does not hear of it: it stays unread and can be opened again.
    func openConversation(of row: InboxRow) {
        if !row.isRead { Task { try? await activity.markRead(row) } }
        navigation.open(
            .conversation(
                account: row.account, channelId: row.channelId,
                message: .ifHere(row.messageId)))
    }

    func markRead(_ row: InboxRow) {
        Task {
            do {
                try await activity.markRead(row)
            } catch {
                outcomes.report(String(localized: "Couldn’t mark it as read.")) {
                    self.markRead(row)
                }
            }
        }
    }

    /// Returns once every server has answered.
    func markActivityRead() async {
        do {
            try await activity.markAllRead()
        } catch {
            outcomes.report(String(localized: "Couldn’t mark them as read.")) {
                Task { await self.markActivityRead() }
            }
        }
    }

    /// For somebody who asked for it and looks at the top of the list, not at its end.
    func refreshActivity() async {
        await activity.reload()
        guard !activity.incomplete.isEmpty else { return }
        outcomes.report(String(localized: "Couldn’t load notifications")) {
            Task { await self.refreshActivity() }
        }
    }
}
