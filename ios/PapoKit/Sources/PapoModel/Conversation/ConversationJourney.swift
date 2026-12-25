//! The jumps that a reader asks for, and the ones that lead to one message. How a jump goes, and the
//! windows it needs, is `ConversationVisit`'s.

public import PapoFFI

/// The message that a conversation is opened for.
public enum ConversationGoal: Hashable, Sendable {
    /// One that this device may not have, such as a notification's. Nothing is said when it is not
    /// found: the conversation was asked for as well.
    case ifHere(String)
    /// One that a search found, however far back.
    case found(FfiHistoryCursor)
}

extension ConversationGoal {
    var messageId: String {
        switch self {
        case .ifHere(let id): id
        case .found(let cursor): cursor.id
        }
    }

    var place: ConversationPlace {
        switch self {
        case .ifHere(let id): .messageIfFound(id)
        case .found(let cursor): .message(cursor)
        }
    }

    /// Nil when nobody has to hear how it goes.
    var journey: ConversationVisit.Journey? {
        switch self {
        case .ifHere: nil
        case .found: .found
        }
    }
}

extension ConversationVisit {
    /// What the reader asked for and waits to see. What was shown stays until it is there.
    public enum Journey: Equatable, Sendable {
        /// The newest message, or the first of the new ones.
        case new
        /// The message that a reply answers.
        case original
        case pinned
        /// What a search found.
        case found
        case oldestSkipped
    }

    /// Goes to the message that a reply answers.
    public func goToOriginal(_ messageId: String) {
        go(to: messageId, orOpen: .messageId(messageId), as: .original)
    }

    /// Goes to a message that `PinnedMessages` has, however far back it is.
    public func goToPinned(_ message: MessageRow) {
        guard let createdAt = message.message?.snapshot().createdAt else { return }
        let cursor = FfiHistoryCursor(createdAt: createdAt, id: message.id)
        go(to: message.id, orOpen: .message(cursor), as: .pinned)
    }

    /// Goes to a message that a search found here.
    public func goToFound(_ place: FfiHistoryCursor) {
        go(to: place.id, orOpen: .message(place), as: .found)
    }
}
