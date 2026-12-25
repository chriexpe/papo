//! Everything one unsent message holds, as a value. The SDK stores it and sends it.

import PapoFFI

public struct MessageDraft: Sendable {
    public var text = DraftText()
    public var reply: Reply?
    /// The files that go with it, in order. The text may be empty then.
    public var attachments: [DraftAttachment] = []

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
        attachments = stored.attachments.compactMap(DraftAttachment.init(stored:))
        if case .remote(let messageId) = stored.replyTo {
            reply = Reply(messageId: messageId, notifiesAuthor: stored.notifyReply)
        }
    }

    /// Whether there is anything to send.
    public var hasContent: Bool { hasText || !attachments.isEmpty }

    var hasText: Bool {
        text.text.contains { !$0.isWhitespace }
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

    private func message(with attachments: [FfiOutgoingAttachment]) -> FfiOutgoingMessage {
        let content = text.wireText
        return FfiOutgoingMessage(
            content: content,
            replyTo: reply.map { .remote(id: $0.messageId) },
            embeds: [],
            attachments: attachments,
            gif: nil,
            emoji: parseMessageContent(source: content).emojiUsed(),
            notifyReply: reply?.notifiesAuthor)
    }
}
