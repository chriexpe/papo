//! The jumps that a reader asks for, and the ones that lead to one message. How a jump goes, and the
//! windows it needs, is `ConversationVisit`'s.

public import PapoFFI

extension ConversationVisit {
    /// What the reader asked for and waits to see. What was shown stays until it is there.
    public enum Journey: Equatable, Sendable {
        /// The newest message, or the first of the new ones.
        case new
        /// The message that a reply answers.
        case original
        case pinned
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
}
