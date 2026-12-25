//! What Chats does with a channel besides opening it. A failure goes to the pill at the top: the
//! menu that asked is gone by then.

import PapoFFI
import PapoModel
import SwiftUI

extension AppModel {
    func markRead(_ channel: FfiChannelItem, of account: FfiAccountId) {
        guard let account = open[account] else { return }
        Task {
            do {
                try await account.markRead(channelId: channel.id)
            } catch {
                outcomes.report(String(localized: "Couldn’t mark the channel as read.")) {
                    self.markRead(channel, of: account.id)
                }
            }
        }
    }
}
