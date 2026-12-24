//! Everything one unsent message holds, as a value. The SDK stores it and sends it.

import PapoFFI

public struct MessageDraft: Sendable {
    public var text = DraftText()
    public var reply: Reply?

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

    init(_ stored: FfiOutgoingMessage, text: FfiDecodedMentions) {
        self.text = DraftText(text)
        if case .remote(let messageId) = stored.replyTo {
            reply = Reply(messageId: messageId, notifiesAuthor: stored.notifyReply)
        }
    }

    /// Whether there is anything to send.
    public var hasContent: Bool {
        text.text.contains { !$0.isWhitespace }
    }

    var message: FfiOutgoingMessage {
        let content = text.wireText
        return FfiOutgoingMessage(
            content: content,
            replyTo: reply.map { .remote(id: $0.messageId) },
            embeds: [],
            attachments: [],
            gif: nil,
            emoji: parseMessageContent(source: content).emojiUsed(),
            notifyReply: reply?.notifiesAuthor)
    }

    var stored: FfiDraftBody {
        FfiDraftBody(message: message, mentions: text.mentions.map(\.userId))
    }
}
