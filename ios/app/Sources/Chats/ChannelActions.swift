//! What Chats does with a channel besides opening it. A failure goes to the pill at the top: the
//! menu that asked is gone by then.

import PapoFFI
import PapoModel
import SwiftUI

extension AppModel {
    func markRead(_ channel: FfiChannelItem, of account: FfiAccountId) {
        attempt(with: account, orReport: String(localized: "Couldn’t mark the channel as read.")) {
            try await $0.markRead(channelId: channel.id)
        }
    }

    /// From now on, also when it is tried again.
    func mute(_ channel: FfiChannelItem, of account: FfiAccountId, for length: MuteLength) {
        attempt(with: account, orReport: String(localized: "Couldn’t mute the channel.")) {
            try await $0.mute(channelId: channel.id, for: length, from: .now)
        }
    }

    func unmute(_ channel: FfiChannelItem, of account: FfiAccountId) {
        attempt(with: account, orReport: String(localized: "Couldn’t unmute the channel.")) {
            try await $0.unmute(channelId: channel.id)
        }
    }

    /// Does nothing for an account that is not open any more. The next try may find it with another
    /// session.
    private func attempt(
        with id: FfiAccountId, orReport problem: String,
        _ change: @escaping (OpenAccount) async throws -> Void
    ) {
        guard let account = open[id] else { return }
        Task {
            do {
                try await change(account)
            } catch {
                outcomes.report(problem) {
                    self.attempt(with: id, orReport: problem, change)
                }
            }
        }
    }
}
