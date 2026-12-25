//! A message that a search found, and where it is.

public import PapoFFI

public struct SearchHit: Identifiable, Sendable {
    /// How much of the message is known.
    public enum Extent: Equatable, Sendable {
        /// Its words, which are all that the server tells of what it finds. The rest may come.
        case words
        /// All of it, with its files and the cards of its links.
        case whole
        /// Its words, and the rest will not come.
        case onlyWords
    }

    /// The message's.
    public let id: String
    public let channelId: String
    /// As the server called it when it answered. Nil for a direct conversation.
    public let channelName: String?
    /// The username of its author, who may have left the server.
    public let authorName: String?
    /// Where in its conversation it is, however far back.
    public let place: FfiHistoryCursor
    public private(set) var extent = Extent.words

    private(set) var message: FfiMessage
    /// What the SDK finds the rest by.
    let source: FfiSearchHit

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
        source = hit
    }

    func says(theSameAs other: FfiMessage) -> Bool {
        message.snapshot().content == other.snapshot().content
    }

    /// Nothing more is to be known after this. Nil when the message was not found.
    mutating func settle(as whole: FfiMessage?) {
        extent = whole == nil ? .onlyWords : .whole
        if let whole { message = whole }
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
