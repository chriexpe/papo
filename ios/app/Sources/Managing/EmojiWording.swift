//! How the changes of a server's emoji and the problems with a name are put into words.

import PapoFFI
import PapoModel
import SwiftUI

extension EmojiChange: SavableChange {
    func carryOut(for account: OpenAccount) async throws {
        try await account.emojiManagement.carryOut(self)
    }

    var problem: LocalizedStringResource {
        switch self {
        case .add: "Couldn’t add :\(name):."
        case .delete: "Couldn’t delete :\(name):."
        }
    }

    var success: String {
        switch self {
        case .add: String(localized: "Emoji added")
        case .delete: String(localized: "Emoji deleted")
        }
    }
}

extension FfiEmojiNameProblem {
    var words: LocalizedStringResource {
        switch self {
        case .empty: "Give the emoji a name."
        case .tooLong: "This name is too long."
        case .unwritable: "No spaces or colons: it’s written between colons."
        case .taken: "An emoji already has this name."
        }
    }
}
