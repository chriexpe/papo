//! Where the "New messages" line stands. The SDK's mark goes on as messages are read; the line stays
//! for the whole visit, so that it does not run away from the person who reads towards it.

struct NewMessagesLine: Equatable {
    /// The message that the line stands above.
    private(set) var messageId: String?

    private var hasOpened = false

    /// The line once these rows show, with the mark that they have.
    ///
    /// What is there when the conversation opens is new, wherever it opens. Later on only what
    /// arrives unseen gets a line: someone who watches the newest messages needs none.
    func showing(_ rows: [TimelineRow], seesNewest: Bool) -> NewMessagesLine {
        var line = self
        line.hasOpened = true
        if messageId == nil, !hasOpened || !seesNewest {
            line.messageId = rows.firstUnread
        }
        return line
    }
}

extension [TimelineRow] {
    /// The first message after the unread mark that somebody else wrote: nobody has to be told of
    /// their own. A day heading may stand between the two.
    fileprivate var firstUnread: String? {
        guard let mark = firstIndex(where: { $0.id == .unread }) else { return nil }
        return self[mark...].lazy.compactMap(\.message).first { !$0.isOwn }?.id
    }
}
