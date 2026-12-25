//! What Direct shows and what its tab counts, from every open account together.

public import PapoFFI

public enum DirectContent: Equatable, Sendable {
    /// Not known yet which accounts are saved, or a server that can be heard has not said yet which
    /// conversations there are.
    case loading
    /// Another account may have some: it waits for its server or for a sign-in. Also without any.
    case waiting
    /// Nobody has a direct conversation.
    case empty
    /// Newest activity first.
    case conversations([FfiDirectMessageItem])
}

extension DirectList {
    public func content(of accounts: Accounts, open: OpenAccounts) -> DirectContent {
        if !conversations.isEmpty { return .conversations(conversations) }
        guard accounts.isLoaded else { return .loading }
        let saved = accounts.accounts.map { open[$0.id] }
        if saved.contains(where: { $0?.isBeingTold == true }) { return .loading }
        let everyoneKnows = saved.allSatisfy { $0?.badges.isComplete == true }
        return everyoneKnows && !saved.isEmpty ? .empty : .waiting
    }

    /// How many messages of the listed conversations were not read yet.
    public func badge(open: OpenAccounts) -> UnreadBadge {
        .total(of: conversations.lazy.map(open.badge(of:)))
    }
}

extension OpenAccount {
    /// Without a connection nobody can say when the server's answer comes.
    fileprivate var isBeingTold: Bool { !badges.isComplete && facts.connection.trouble == nil }
}

extension OpenAccounts {
    public func badge(of conversation: FfiDirectMessageItem) -> UnreadBadge {
        self[conversation.account]?.badges[conversation.channelId] ?? .none
    }
}
