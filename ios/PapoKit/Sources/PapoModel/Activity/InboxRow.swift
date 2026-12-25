//! One notification as Activity lists it: who wrote what, in which conversation, and when. The
//! names of people and channels are not here, since they change while the list shows.

public import Foundation
public import PapoFFI

public struct InboxRow: Identifiable, Equatable, Sendable {
    /// Two servers may give a notification the same ID.
    public struct ID: Hashable, Sendable {
        public let account: FfiAccountId
        let notificationId: String
    }

    public let id: ID
    public let channelId: String
    public let messageId: String
    public let author: FfiAuthorIdentity
    public let avatar: FfiAvatarOwner?
    /// Whether the message names the account itself, not everyone.
    public let namesYou: Bool
    /// When the notification was made.
    public let madeAt: Date
    public internal(set) var isRead: Bool

    private let runs: [MessageText.Run]

    public var account: FfiAccountId { id.account }

    /// Everyone the text mentions.
    public var mentioned: Set<String> {
        Set(
            runs.compactMap { run in
                if case .person(let id) = run.content { id } else { nil }
            })
    }

    /// The beginning of the message on one line. `spoiler` stands for a hidden part. Nil without a
    /// text, as for a picture.
    public func words(_ names: MentionNames, spoiler: String) -> String? {
        let words = runs.words(names) { _, _ in spoiler }
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? nil : words
    }
}

extension InboxRow {
    /// Nil without what the SDK makes sure of before it hands out a notification.
    init?(_ view: FfiNotificationRecordView) {
        guard let id = view.id, let channelId = view.channelId, let messageId = view.messageId,
            let madeAt = view.createdAt.flatMap(Date.init(serverTime:))
        else { return nil }
        self.id = ID(account: view.account, notificationId: id)
        self.channelId = channelId
        self.messageId = messageId
        self.madeAt = madeAt
        author = FfiAuthorIdentity(of: view)
        avatar = FfiAvatarOwner(of: view)
        namesYou = view.actualMention
        // One of which nobody knows whether it was read counts as read.
        isRead = view.read ?? true
        runs = Self.runs(of: view.messageContent ?? "")
    }

    private static func runs(of source: String) -> [MessageText.Run] {
        let runs = lines(of: source)
        let isCut = source.unicodeScalars.count >= mostCharacters
        guard isCut, runs.contains(where: \.hasSpoilerMark) else { return runs }
        // A spoiler that lost its end would show its words, so it gets another one.
        return lines(of: source + "||")
    }

    private static func lines(of source: String) -> [MessageText.Run] {
        MessageTextReader.lines(of: parseMessageContent(source: source).blocks())
    }

    /// The backend cuts the text of a notification there.
    private static let mostCharacters = 512
}

extension MessageText.Run {
    /// Whether a mark stands in the text that begins no spoiler.
    fileprivate var hasSpoilerMark: Bool {
        guard spoiler == nil, case .text(let text) = content else { return false }
        return text.contains("||")
    }
}

// The SDK decides both for the messages of a conversation and leaves them open here.

extension FfiAuthorIdentity {
    fileprivate init(of view: FfiNotificationRecordView) {
        self =
            if let outside = view.externalAuthor {
                .external(author: outside)
            } else if view.webhookId != nil {
                .app
            } else if let person = view.authorId {
                .person(userId: person)
            } else {
                .unavailable
            }
    }
}

extension FfiAvatarOwner {
    fileprivate init?(of view: FfiNotificationRecordView) {
        if let outside = view.externalAuthor {
            guard let address = outside.avatarUrl, let owner = Self(relayed: address) else {
                return nil
            }
            self = owner
        } else if let webhook = view.webhookId {
            self = .webhook(webhookId: webhook)
        } else if let person = view.authorId {
            self = .user(userId: person)
        } else {
            return nil
        }
    }

    /// The picture of someone outside, when the server itself passes it on. The app asks no other.
    private init?(relayed address: String) {
        guard let route = address.wholeMatch(of: /\/(webhooks|users)\/([0-9A-Fa-f-]{36})\/avatar/)
        else { return nil }
        let id = String(route.2)
        self = route.1 == "users" ? .user(userId: id) : .webhook(webhookId: id)
    }
}
