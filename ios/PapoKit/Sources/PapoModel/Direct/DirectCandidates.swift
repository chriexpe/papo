//! Whom a new message can go to: the people of every open account together. Who counts, who matches
//! what was typed, and in which order they come, is the SDK's to say.

public import Observation
public import PapoFFI

/// Keep one for as long as somebody chooses, and `follow` meanwhile.
@MainActor
@Observable
public final class DirectCandidates {
    public enum Content: Equatable, Sendable {
        /// A server that can be heard has not said yet who is on it.
        case loading
        case nobody
        /// Somebody on two servers is in it twice.
        case people([FfiDirectCandidate])
    }

    /// What is typed: a part of a name or a username.
    public var search = ""

    /// Nil until the first answer.
    private var found: [FfiDirectCandidate]?

    private let accounts: Accounts
    private let open: OpenAccounts

    public init(accounts: Accounts, open: OpenAccounts) {
        self.accounts = accounts
        self.open = open
    }

    public var content: Content {
        guard let found else { return .loading }
        guard found.isEmpty else { return .people(found) }
        return openAccounts.contains(where: \.isBeingToldItsPeople) ? .loading : .nobody
    }

    /// Everything that the SDK's answer depends on.
    private struct Question: Sendable {
        let search: String
        let sessions: [FfiSession]
        let people: [[FfiMemberItem]]
        let blocked: [Set<String>]
    }

    /// Asks again with every change of what is typed, of the open accounts and of their people, until
    /// the task is cancelled.
    public func follow() async {
        for await question in Observations({ self.question }) {
            let (sessions, search) = (question.sessions, question.search)
            // A large server has thousands of people.
            let found = try? await runBlocking {
                directCandidates(sessions: sessions, query: search)
            }
            guard !Task.isCancelled else { return }
            self.found = found
        }
    }

    private var question: Question {
        let open = openAccounts
        return Question(
            search: search, sessions: open.map(\.session), people: open.map(\.people.members),
            blocked: open.map(\.blocks.all))
    }

    /// In the order the servers have in the app, which decides between two people of one name.
    private var openAccounts: [OpenAccount] {
        accounts.servers.flatMap { server in
            accounts.accounts.filter { $0.id.serverId == server.id }.compactMap { open[$0.id] }
        }
    }
}

extension OpenAccount {
    /// Without a connection nobody can say when the server's answer comes.
    fileprivate var isBeingToldItsPeople: Bool {
        facts.roster.listing == .loading && facts.connection.trouble == nil
    }
}
