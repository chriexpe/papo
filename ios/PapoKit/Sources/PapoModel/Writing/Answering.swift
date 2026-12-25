//! Answering a message: which one, and whether its author is told. Both are part of the draft, so
//! they are stored with it and come back with it.

public import PapoFFI

extension Composer {
    /// The message that what the field shows is about.
    public var target: String? { edit?.messageId ?? draft.reply?.messageId }

    /// Starts to answer a message; what is written stays, but an edit ends unsaved. `notifying` is where the @ starts, by
    /// `ReplyDefault`. Whoever answers themselves has no such choice, which leaves it to the
    /// account.
    public func answer(_ message: MessageRow, notifying: Bool) {
        cancelEditing()
        // The person may have changed the @ since.
        guard draft.reply?.messageId != message.id else { return }
        reply(to: .init(messageId: message.id, notifiesAuthor: message.isOwn ? nil : notifying))
    }
}
