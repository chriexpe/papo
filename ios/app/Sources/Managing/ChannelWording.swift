//! How the channels of a server and their changes are put into words.

import PapoFFI
import PapoModel
import SwiftUI

extension FfiChannelItem {
    var shownName: String { name ?? String(localized: "Unnamed") }
}

extension FfiChannelKind {
    var name: String {
        switch self {
        case .text: String(localized: "Text channel")
        case .voice: String(localized: "Voice channel")
        case .category: String(localized: "Category")
        }
    }
}

extension ChannelRight {
    var name: String {
        switch self {
        case .read: String(localized: "Read the channel")
        case .send: String(localized: "Send messages")
        case .delete: String(localized: "Delete messages")
        case .voice: String(localized: "Connect to voice")
        }
    }
}

extension LocalizedStringResource {
    static var nameTaken: Self { "Something else on this server already has this name." }
}

extension ChannelChange: SavableChange {
    func carryOut(for account: OpenAccount) async throws {
        try await account.channelManagement.carryOut(self)
    }

    var problem: LocalizedStringResource {
        switch self {
        case .creation(let new):
            new.kind == .category
                ? "Couldn’t create the category." : "Couldn’t create the channel."
        case .name: "Couldn’t save the name."
        case .topic: "Couldn’t save the topic."
        case .place: "Couldn’t move it."
        case .newRole: "Couldn’t add the role."
        case .right: "Couldn’t save this permission."
        case .roleRemoval: "Couldn’t remove the role."
        case .deletion: "Couldn’t delete it."
        }
    }

    func refusal(_ reason: FfiOperationError) -> LocalizedStringResource? {
        switch ChannelRefusal(reason, of: self) {
        case .nameTaken: .nameTaken
        case .tooMany: "This server can’t have more channels."
        case .noSuchPlace: problem
        case nil: nil
        }
    }
}
