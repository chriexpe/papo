//! Everything one unsent message holds, as a value. The SDK stores it and sends it.

import PapoFFI

public struct MessageDraft: Sendable {
    public var text = DraftText()
    public var reply: Reply?
    /// The files that go with it, in order. The text may be empty then.
    public var attachments: [DraftAttachment] = []
    /// Written for it, at most `[WrittenCard].most`. The text may be empty then too.
    public var cards: [WrittenCard] = []

    /// The message being answered.
    public struct Reply: Equatable, Sendable {
        public var messageId: String
        /// Whether its author is notified. Nil leaves that to the account's setting.
        public var notifiesAuthor: Bool?

        public init(messageId: String, notifiesAuthor: Bool? = nil) {
            self.messageId = messageId
            self.notifiesAuthor = notifiesAuthor
        }
    }

    public init() {}

    @MainActor
    init(_ stored: FfiOutgoingMessage, text: FfiDecodedMentions) {
        self.text = DraftText(text)
        let files = stored.attachments.map(DraftAttachment.init(stored:))
        attachments = files
        cards = stored.embeds.map { WrittenCard($0, files: files) }
        if case .remote(let messageId) = stored.replyTo {
            reply = Reply(messageId: messageId, notifiesAuthor: stored.notifyReply)
        }
    }

    /// Whether there is anything to send.
    public var hasContent: Bool { hasText || !attachments.isEmpty || !cards.isEmpty }

    var hasText: Bool {
        text.text.contains { !$0.isWhitespace }
    }

    /// Whether there is nothing in it that a person would miss.
    var isEmpty: Bool { !hasContent && reply == nil }

    /// All of it after `earlier` ones, as one message. Nil when that is more than one can hold.
    @MainActor
    func following(_ earlier: [MessageDraft]) -> MessageDraft? {
        var whole = self
        for draft in earlier.reversed() { whole.text.prepend(draft.text) }
        whole.reply = reply ?? earlier.lazy.compactMap(\.reply).first
        whole.attachments = earlier.flatMap(\.attachments) + attachments
        whole.cards = earlier.flatMap(\.cards) + cards
        let fits = whole.attachments.fitOneMessage && whole.cards.count <= [WrittenCard].most
        return fits ? whole : nil
    }

    /// As it is sent: also with files that are still being copied.
    @MainActor
    func message(in session: FfiSession) throws -> FfiOutgoingMessage {
        message(with: try attachments.map { try $0.outgoing(in: session) })
    }

    /// As it is stored, which only takes files that the SDK has.
    @MainActor
    var stored: FfiDraftBody {
        FfiDraftBody(
            message: message(with: attachments.compactMap(\.stored)),
            mentions: text.mentions.map(\.userId))
    }

    @MainActor
    private func message(with files: [FfiOutgoingAttachment]) -> FfiOutgoingMessage {
        let content = text.wireText
        return FfiOutgoingMessage(
            content: content,
            replyTo: reply.map { .remote(id: $0.messageId) },
            embeds: cards.map { $0.input(files: attachments) },
            attachments: files,
            gif: nil,
            emoji: parseMessageContent(source: content).emojiUsed(),
            notifyReply: reply?.notifiesAuthor)
    }
}
