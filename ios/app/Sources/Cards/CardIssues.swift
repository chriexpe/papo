//! What the app says about a card that the server would refuse.

import PapoFFI
import PapoModel
import SwiftUI

struct CardIssueLine: View {
    let issue: FfiEmbedInputIssue

    var body: some View {
        Text(verbatim: issue.words)
            .font(.footnote)
            .foregroundStyle(Color.papoDangerText)
            .accessibilityIdentifier("card-issue")
    }
}

extension FfiEmbedInputIssue {
    var words: String {
        switch problem {
        case .tooLong(let limit) where part == .totalText:
            String(localized: "All cards together can have \(Int(limit)) characters.")
        case .tooLong(let limit):
            String(localized: "Up to \(Int(limit)) characters.")
        case .tooMany(let limit):
            String(localized: "Up to \(Int(limit)).")
        case .empty:
            String(localized: "Add text, a link, a field or media to this card, or remove it.")
        case .link:
            String(
                localized:
                    "Use a full address without a password or a port of its own. Pictures and videos need https."
            )
        case .attachment:
            String(
                localized:
                    "Choose the picture again. It isn’t in the message any more, is a spoiler, or shares its name with another file."
            )
        case .mediaType:
            String(localized: "Choose a supported image or video format.")
        case .colour, .unsupported:
            String(localized: "The server doesn’t take this.")
        }
    }
}

extension [FfiEmbedInputIssue] {
    /// Two fields can break the same rule.
    var withoutRepeats: [FfiEmbedInputIssue] {
        var seen = Set<FfiEmbedInputIssue>()
        return filter { seen.insert($0).inserted }
    }

    /// Those of one card among `cards`.
    func about(_ id: WrittenCard.ID, in cards: [WrittenCard]) -> [FfiEmbedInputIssue] {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return [] }
        return filter { !$0.isAboutAll && $0.embedIndex == UInt64(index) }
    }
}
