//! A message that a search found, and where it is.

public import PapoFFI

public struct SearchHit: Identifiable, Sendable {
    /// The message's.
    public let id: String
    public let channelId: String
    /// As the server called it when it answered. Nil for a direct conversation.
    public let channelName: String?
    /// The username of its author, who may have left the server.
    public let authorName: String?
    /// Where in its conversation it is, however far back.
    public let place: FfiHistoryCursor

    let message: FfiMessage

    /// Nil for one that nothing can lead to.
    init?(_ hit: FfiSearchHit) {
        let found = hit.snapshot()
        let message = found.message.snapshot()
        guard let id = message.id, let createdAt = message.createdAt else { return nil }
        self.id = id
        channelId = found.channelId
        channelName = found.channelName
        authorName = found.authorUsername
        place = FfiHistoryCursor(createdAt: createdAt, id: id)
        self.message = found.message
    }
}

extension OpenAccount {
    /// What was found, as a message to look at. Reads its text anew, so ask once for each time it
    /// is drawn.
    public func message(of hit: SearchHit) -> MessageRow {
        MessageRow(
            id: hit.id, message: hit.message,
            content: emojis.parse(hit.message.snapshot().content ?? ""), reply: nil, pending: nil,
            userId: id.userId, attention: nil)
    }
}
