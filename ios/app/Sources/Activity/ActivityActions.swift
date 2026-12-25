//! What Activity does with the notifications.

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
                account: row.account, channelId: row.channelId, message: row.messageId))
    }
}
