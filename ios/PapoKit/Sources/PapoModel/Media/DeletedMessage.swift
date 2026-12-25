//! Whether a message is gone for good, for what outlives its row.

extension ConversationWindow {
    /// Whether somebody deleted the message. Its row says nothing of that when it is missing: this
    /// window may show another part of the conversation.
    public func wasDeleted(_ messageId: String) async -> Bool {
        let isLoaded = timeline.image?.rows.contains { $0.id == .message(messageId) } ?? false
        guard !isLoaded, case .deleted = await original(messageId) else { return false }
        return true
    }
}
