//! The texts that a person writes about themselves: what each says now, and what a server takes.

import Foundation
public import PapoFFI

public enum ProfileText: CaseIterable, Identifiable, Sendable {
    /// Shows in place of the username.
    case displayName
    /// Stands beside their presence.
    case statusMessage
    case about
    /// Follows their name while they type.
    case typingPhrase

    public var id: Self { self }

    public var limit: TextLimit {
        switch self {
        case .displayName: .displayName
        case .statusMessage: .statusMessage
        case .about: .about
        case .typingPhrase: .typingPhrase
        }
    }

    /// What it says in a profile, or nil when it says nothing.
    public func words(in profile: FfiProfileItem?) -> String? {
        switch self {
        case .displayName: profile?.member.nickname?.statement
        case .statusMessage: profile?.statusMessage?.statement
        case .about: profile?.about
        case .typingPhrase: profile?.typingPhrase?.statement
        }
    }

    /// Only this one, whose empty text takes it away. The SDK leaves the others as they are.
    func change(to words: String) -> FfiProfileChange {
        var change = FfiProfileChange(
            nickname: nil, statusMessage: nil, description: nil, typing: nil)
        switch self {
        case .displayName: change.nickname = words
        case .statusMessage: change.statusMessage = words
        case .about: change.description = words
        case .typingPhrase: change.typing = words
        }
        return change
    }
}

/// One of the texts while it is written.
public struct ProfileTextEntry: Equatable, Sendable {
    public let text: ProfileText
    public var typed: String

    /// Begins with `words`, or with none.
    public init(_ text: ProfileText, words: String?) {
        self.text = text
        typed = words ?? ""
    }

    /// As it is saved: without the blanks around it.
    public var words: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// How much of the limit is used.
    public var count: Int { typed.unicodeScalars.count }

    /// Cuts off what a server would not take.
    public mutating func keepToLimit() { typed = typed.limited(to: text.limit) }
}
