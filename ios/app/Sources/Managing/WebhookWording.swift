//! How a webhook, its channel and its changes are put into words.

import PapoFFI
import PapoModel
import SwiftUI

extension WebhookChange: SavableChange {
    func carryOut(for account: OpenAccount) async throws {
        try await account.webhooks.carryOut(self)
    }

    var problem: LocalizedStringResource {
        switch step {
        case .name: "Couldn’t save the webhook’s name."
        case .picture: "Couldn’t save the webhook’s picture."
        case .noPicture: "Couldn’t remove the webhook’s picture."
        case .revoke: "Couldn’t revoke the webhook."
        }
    }

    var success: String {
        if case .revoke = step { return String(localized: "Webhook revoked") }
        return String(localized: "Saved")
    }
}

extension OpenAccount {
    func shownName(of webhook: FfiWebhook) -> String {
        webhook.shownName ?? String(localized: "Webhook")
    }

    /// Nil for a channel that the account does not see.
    func channelName(ofId id: String?) -> String? {
        channels.channels.first { $0.id == id }?.markedName
    }

    /// Those that hold messages, which a voice channel does, too, in the order of Chats. A webhook can
    /// post in every one of them.
    var messageChannels: [FfiChannelItem] {
        channels.channels.sections().flatMap(\.channels)
            .filter { $0.kind == .text || $0.kind == .voice }
    }
}

extension FfiChannelItem {
    /// A text channel with the mark that everybody knows it by.
    var markedName: String {
        let name = name ?? String(localized: "Channel")
        return kind == .text ? "#\(name)" : name
    }
}
