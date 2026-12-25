//! What a conversation is with, a channel or one person, and the words of its page that depend on it.

import PapoFFI
import SwiftUI

enum ConversationSubject: Equatable {
    case channel(FfiChannelItem)
    case person(name: String)

    var name: String {
        switch self {
        case .channel(let channel): channel.name ?? ""
        case .person(let name): name
        }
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
