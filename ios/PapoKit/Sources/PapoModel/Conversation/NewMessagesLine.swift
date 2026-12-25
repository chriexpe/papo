//! Where the "New messages" line stands. The SDK's mark goes on as messages are read; the line stays
//! for the whole visit, so that it does not run away from the person who reads towards it.

struct NewMessagesLine: Equatable {
    /// The message that the line stands above.
    private(set) var messageId: String?

    private var hasOpened = false
    /// Whether something was skipped on an earlier visit already. Nil until that is known.
    private var wasBehind: Bool?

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

    /// The same line, or one above the oldest skipped message when it stands nowhere yet. More can wait
    /// than the first rows hold: the mark is not among those, and is gone before the others come.
    ///
    /// The first call is for the window that opens the visit, before anything in it counts as read.
    /// `isBehind` says then whether messages are left from an earlier visit, which are not new. With
    /// those, new ones that the first rows do not hold get no line: the SDK knows all that were skipped
    /// as one stretch, and not where in it the new ones begin.
    func orAbove(skipped messageId: String?, isBehind: Bool) -> NewMessagesLine {
        var line = self
        let wasBehind = self.wasBehind ?? isBehind
        line.wasBehind = wasBehind
        if !wasBehind { line.messageId = self.messageId ?? messageId }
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
