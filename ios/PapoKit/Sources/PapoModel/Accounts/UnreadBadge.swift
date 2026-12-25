//! What a channel, a direct conversation or a server has that was not read yet, as the mark on its
//! row tells it. Which messages count, and how many there are, is the SDK's to say.

public import PapoFFI

public struct UnreadBadge: Equatable, Sendable {
    /// What nobody has to look at.
    public static let none = UnreadBadge(mentions: 0, mayBeMore: false, hasUnread: false)

    /// In a direct conversation every message from the other person is one.
    public let mentions: Int
    /// The SDK knows only a part of the messages, so there may be more mentions than these.
    public let mayBeMore: Bool
    public let hasUnread: Bool

    public init(mentions: Int, mayBeMore: Bool, hasUnread: Bool) {
        self.mentions = mentions
        self.mayBeMore = mayBeMore
        self.hasUnread = hasUnread || mentions > 0
    }

    /// Something of which it is not known whether it was read counts as read.
    init(mentions count: FfiUnreadCount, hasUnread: Bool?) {
        let (mentions, mayBeMore) =
            switch count {
            case .exact(let count): (count, false)
            case .atLeast(let count): (count, true)
            }
        self.init(
            mentions: Int(clamping: mentions), mayBeMore: mayBeMore, hasUnread: hasUnread == true)
    }

    /// What several have together.
    static func total(of badges: some Sequence<UnreadBadge>) -> UnreadBadge {
        badges.reduce(.none) { total, badge in
            UnreadBadge(
                mentions: total.mentions + badge.mentions,
                // Not when the part that is not known is one without any mention so far.
                mayBeMore: total.mayBeMore || badge.mentions > 0 && badge.mayBeMore,
                hasUnread: total.hasUnread || badge.hasUnread)
        }
    }

    /// The number of mentions, no longer than its mark has room for. Nil without any.
    public var count: String? {
        if mentions == 0 { return nil }
        if mentions > 99 { return "99+" }
        return mayBeMore ? "\(mentions)+" : "\(mentions)"
    }
}

extension FfiChannelItem {
    public var badge: UnreadBadge {
        badges.map { UnreadBadge(mentions: $0.mentionCount, hasUnread: $0.hasUnread) } ?? .none
    }
}
