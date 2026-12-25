//! One message as its row shows it, read once from the SDK's payload. Names, colours and pictures
//! of people are not here: they can change while the row stays. Drawing is the screen's.

public import Foundation
public import PapoFFI

public struct MessageRow: Identifiable, Sendable {
    /// The server's ID, or the local one of a message the server does not have.
    public let id: String
    public let author: FfiAuthorIdentity
    public let avatar: FfiAvatarOwner?
    public let isOwn: Bool
    /// Nil when the server's time cannot be read.
    public let sentAt: Date?
    public let isEdited: Bool
    /// The text, with an edit that is still on its way already in it. For copying: `text` is what
    /// the row shows of it.
    public let blocks: [FfiBlock]
    /// The text without the links that a card stands for.
    public private(set) var text = MessageText([])
    public private(set) var previews: [LinkPreview] = []
    /// The links in `blocks`, those that a card stands for among them.
    public private(set) var links: [MessageLink] = []
    /// Whether to leave the text out, because what it links to is shown instead.
    public let hidesText: Bool
    public let attachments: [FfiAttachment]
    /// The files of a message that the server does not have, which has no `attachments` then.
    public private(set) var unsentAttachments: [UnsentAttachment] = []
    public let embeds: [FfiEmbed]
    public let reactions: [Reaction]
    public let reply: Reply?
    public let highlight: Highlight?
    /// This device's change that has not settled: the send, or an edit or deletion.
    public let pending: FfiOperation?
    /// The server's payload, for media and actions. An unsent message has none until the server
    /// answered.
    public let message: FfiMessage?

    /// Who wrote it, for telling whether the next message goes on in the same group.
    let writer: Writer?

    public struct Reaction: Hashable, Sendable {
        public let emojiId: String?
        public let unicode: String?
        public let count: Int64
        public let isOwn: Bool
    }

    /// Why the row stands out for this account. The strongest reason wins.
    public enum Highlight: Sendable {
        case mention, everyone, reply
    }

    public struct Reply: Sendable {
        public let original: Original
        /// Nil for an original that is itself unsent.
        public let messageId: String?

        public enum Original: Sendable {
            case known(author: FfiAuthorIdentity, avatar: FfiAvatarOwner?, snippet: FfiSnippet)
            case deleted
            /// Not loaded yet, or still unsent.
            case unknown
        }
    }

    /// The real author. A bridged message is by its outside author, never by the bridge.
    enum Writer: Equatable, Sendable {
        case account(String)
        case outside(source: String, id: String)
    }
}

extension MessageRow {
    /// A message the server has, as the account `userId` sees it.
    init(
        id: String, message: FfiMessage, content: FfiContent, reply: FfiReplyOriginal?,
        pending: FfiOperation?, userId: String, attention: FfiMessageAttention?
    ) {
        let view = message.snapshot()
        var content = content
        var isEdited = view.editedAt != nil
        if case .edit(_, let text, _) = pending?.kind {
            content = parseMessageContent(source: text)
            isEdited = true
        }
        let own = view.ownReactions ?? []

        self.id = id
        author = view.author
        avatar = view.avatar
        isOwn = view.authorId == userId
        sentAt = view.createdAt.flatMap(Date.init(serverTime:))
        self.isEdited = isEdited
        blocks = content.blocks()
        text = MessageText(content.blocks(besideCardsOf: message) ?? blocks)
        previews = message.previews()
        links = blocks.links
        hidesText = view.hidesText
        attachments = view.attachments ?? []
        embeds = view.embeds ?? []
        reactions = (view.reactions ?? []).map { total in
            Reaction(
                emojiId: total.emojiId, unicode: total.unicode, count: total.count ?? 0,
                isOwn: own.contains {
                    $0.emojiId == total.emojiId && $0.unicode == total.unicode
                })
        }
        self.reply = Reply(to: view.replyTo, reply)
        highlight = attention.flatMap(Highlight.init)
        self.pending = pending
        self.message = message
        writer = Writer(view)
    }

    /// A message written here that the server has not shown yet. Nil for any other operation.
    /// `files` are its own.
    init?(
        unsent operation: FfiOperation, files: [UnsentAttachment], reply: FfiReplyOriginal?,
        userId: String
    ) {
        guard case .message(let outgoing) = operation.kind else { return nil }
        let view = operation.message?.snapshot()
        id = operation.id
        author = .person(userId: userId)
        avatar = .user(userId: userId)
        isOwn = true
        sentAt = Date(timeIntervalSince1970: Double(operation.createdAtUs) / 1_000_000)
        isEdited = false
        let content = parseMessageContent(source: outgoing.content)
        blocks = content.blocks()
        text = MessageText(
            operation.message.flatMap(content.blocks(besideCardsOf:)) ?? blocks)
        previews = operation.message?.previews() ?? []
        links = blocks.links
        hidesText = view?.hidesText ?? false
        attachments = view?.attachments ?? []
        unsentAttachments = view == nil ? files : []
        embeds = view?.embeds ?? []
        reactions = []
        self.reply =
            switch outgoing.replyTo {
            case .remote(let id): Reply(to: id, reply)
            case .local: Reply(original: .unknown, messageId: nil)
            case nil: nil
            }
        highlight = nil
        pending = operation
        message = operation.message
        writer = .account(userId)
    }

    /// What the message says, on one line and without what its spoilers hide, or what it is when it
    /// says nothing. An edit that is still on its way counts already, as in the row. Reads the whole
    /// text again, so it is not for every row. Nil when only this device has the message.
    public var snippet: FfiSnippet? {
        message.map { $0.snippet(content: parseMessageContent(source: wireText)) }
    }

    /// The message as one that answers it shows it. Nil for one the server does not have.
    public var asOriginal: Reply.Original? {
        snippet.map { .known(author: author, avatar: avatar, snippet: $0) }
    }

    /// Whether this message goes on in the group of `previous`, the message right above it, and so
    /// repeats neither name nor picture: the same author, less than five minutes apart. A reply
    /// goes on too; it carries its own quote.
    func continues(_ previous: MessageRow) -> Bool {
        guard let writer, writer == previous.writer,
            let sentAt, let before = previous.sentAt
        else { return false }
        // Either way round: an unsent message carries this device's clock, not the server's.
        return abs(sentAt.timeIntervalSince(before)) < 5 * 60
    }
}

extension FfiContent {
    /// The text without the links that a card stands for. Nil when the message has no such card.
    fileprivate func blocks(besideCardsOf message: FfiMessage) -> [FfiBlock]? {
        cardText(message: message, display: .inCard)?.blocks
    }
}

extension MessageRow.Reply {
    fileprivate init?(to messageId: String?, _ original: FfiReplyOriginal?) {
        guard let messageId, !messageId.isEmpty else { return nil }
        self.messageId = messageId
        self.original = Original(original)
    }
}

extension MessageRow.Reply.Original {
    init(_ original: FfiReplyOriginal?) {
        switch original {
        case .held(_, let message, let content):
            let view = message.snapshot()
            self = .known(
                author: view.author, avatar: view.avatar, snippet: message.snippet(content: content)
            )
        case .deleted: self = .deleted
        case .local, .unknown, nil: self = .unknown
        }
    }
}

extension MessageRow.Highlight {
    /// A reply that pings you counts as a mention; a quiet one is only a reply.
    fileprivate init?(_ attention: FfiMessageAttention) {
        if attention.mentionsYou || attention.replyPingsYou {
            self = .mention
        } else if attention.mentionsEveryone {
            self = .everyone
        } else if attention.repliesToYou {
            self = .reply
        } else {
            return nil
        }
    }
}

extension MessageRow.Writer {
    /// Nil when the payload does not say who it is. Such a message is in no one's group.
    fileprivate init?(_ view: FfiMessageView) {
        if case .external(let outside) = view.author {
            guard let source = outside.source, let id = outside.id else { return nil }
            self = .outside(source: source, id: id)
        } else if let id = view.authorId {
            self = .account(id)
        } else {
            return nil
        }
    }
}

extension Date {
    /// A time as the server writes it, with or without fractions of a second.
    init?(serverTime: String) {
        let whole = Date.ISO8601FormatStyle()
        let time =
            (try? whole.year().month().day().dateSeparator(.dash)
                .time(includingFractionalSeconds: true).timeZone(separator: .colon)
                .parse(serverTime)) ?? (try? whole.parse(serverTime))
        guard let time else { return nil }
        self = time
    }
}
