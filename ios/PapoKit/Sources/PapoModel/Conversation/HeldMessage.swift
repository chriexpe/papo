//! A message that something was opened for, such as a panel of what can be done with it, while the
//! conversation goes on under that.

@MainActor
public struct HeldMessage: Identifiable {
    /// As it was then.
    private let message: MessageRow
    /// Where it was then.
    private let window: ConversationWindow?

    public nonisolated var id: String { message.id }

    public init(_ message: MessageRow, in window: ConversationWindow?) {
        self.message = message
        self.window = window
    }

    /// As it is now, or as it was last when the window that shows does not have it.
    public func row(in shown: ConversationWindow?) -> MessageRow {
        found(in: shown) ?? found(in: window) ?? message
    }

    private func found(in window: ConversationWindow?) -> MessageRow? {
        window?.timeline.image?.rows.lazy.compactMap(\.message).first { $0.id == id }
    }

    /// Whether it is gone, or the whole conversation. Not while that is read again, and not when a
    /// jump that arrived has put another window in the place of its own: that one is for another part
    /// of the history, and says nothing about this message.
    public func isGone(from shown: ConversationWindow?) -> Bool {
        guard let timeline = shown?.timeline else { return false }
        guard timeline.closedReason == nil else { return true }
        return shown === window && timeline.image != nil && found(in: shown) == nil
    }
}
