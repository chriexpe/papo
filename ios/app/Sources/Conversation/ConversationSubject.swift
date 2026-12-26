//! What a conversation is with, a channel or one person, and the words of its page that depend on it.

import PapoFFI
import SwiftUI

enum ConversationSubject: Equatable {
    case channel(FfiChannelItem)
    case person(id: String, name: String)

    init(_ conversation: FfiDirectMessageItem) {
        self = .person(id: conversation.userId, name: conversation.shownName)
    }

    var name: String {
        switch self {
        case .channel(let channel): channel.name ?? ""
        case .person(_, let name): name
        }
    }

    /// As it is called away from its own page.
    var place: String {
        if case .channel(let channel) = self, channel.kind == .text { "#\(name)" } else { name }
    }

    /// Whom a direct conversation is with.
    var person: String? {
        if case .person(let id, _) = self { id } else { nil }
    }

    /// In the empty text field.
    var prompt: String {
        switch self {
        case .channel(let channel):
            channel.kind == .text
                ? String(localized: "Message #\(name)") : String(localized: "Message \(name)")
        case .person:
            // The same English as for a channel that is no text channel, and other Portuguese.
            String(localized: "Message to a person", defaultValue: "Message \(name)")
        }
    }
}
