//! The direct conversations of every open account as one list. Its order, newest activity first, is
//! the SDK's; what is unread in each is `ConversationBadges`'.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class DirectList {
    public private(set) var conversations: [FfiDirectMessageItem] = [] {
        didSet {
            for conversation in conversations {
                listed.insert(Person(account: conversation.account, userId: conversation.userId))
            }
        }
    }

    /// Everyone with whom a conversation was listed since the app started.
    @ObservationIgnored private var listed: Set<Person> = []

    private struct Person: Hashable {
        let account: FfiAccountId
        let userId: String
    }

    public init() {}

    /// Nil when it is no direct conversation of this account, or the SDK has not listed it yet.
    public subscript(account: FfiAccountId, channelId: String) -> FfiDirectMessageItem? {
        conversations.first { $0.channelId == channelId && $0.account == account }
    }

    /// Whether a conversation with this person is listed or was since the app started.
    func hasListed(_ userId: String, of account: FfiAccountId) -> Bool {
        listed.contains(Person(account: account, userId: userId))
    }

    /// Takes a conversation out of the list until somebody writes in it again. Nothing in it is lost, and
    /// the other person is not told. Throws what kept the server from taking that or from answering.
    public func close(_ conversation: FfiDirectMessageItem, of session: FfiSession) async throws {
        _ = try await session.operations().closeDirectConversation(
            conversationId: conversation.channelId)
    }

    /// Follows the conversations of the accounts that are open, until the task is cancelled. The
    /// SDK lists a fixed set of accounts, so this starts again whenever one comes or goes.
    public func follow(_ accounts: Accounts) async {
        var following: Task<Void, Never>?
        defer { following?.cancel() }
        for await sessions in Observations({ accounts.sessions }) {
            following?.cancel()
            following = Task { await self.follow(Array(sessions.values)) }
        }
    }

    /// Starts again from the current list when following fails, until every account closes.
    private func follow(_ sessions: [FfiSession]) async {
        if sessions.isEmpty { conversations = [] }
        while !Task.isCancelled, sessions.contains(where: { !$0.isClosed() }) {
            try? await followOnce(sessions)
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    private func followOnce(_ sessions: [FfiSession]) async throws {
        let subscription = observeDirectMessages(sessions: sessions)
        conversations = subscription.snapshot().items
        try await PapoModel.follow(subscription) { update in
            try self.conversations.apply(update.diffs.map(\.listEdit))
        }
    }
}

extension FfiDirectMessageItem {
    /// The other person's name, or nil when there is none to show.
    public var name: String? { displayName(nickname: nickname, username: username) }
}
