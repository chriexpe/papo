//! The people of a server whom somebody looks for, to give them a role or to ban them. Who matches what
//! was typed and in which order they come is the SDK's to say.

public import Observation
public import PapoFFI

/// Keep one for as long as the page shows, and `follow` meanwhile.
@MainActor
@Observable
public final class MemberSearch {
    /// What is typed: a part of a name, a username after `@`, or how an ID begins.
    public var query = ""

    /// Everyone whom it finds, the banned too. Nil until the first answer.
    public private(set) var found: [FfiMemberItem]?

    private let account: OpenAccount

    public init(_ account: OpenAccount) { self.account = account }

    /// Everything that the SDK's answer depends on.
    private struct Question: Sendable {
        let query: String
        let people: [FfiMemberItem]
    }

    /// Asks again with every change of what is typed and of the server's people, until the task is
    /// cancelled.
    public func follow() async {
        let session = account.session
        for await question in Observations({ self.question }) {
            // A large server has thousands of people.
            let found = try? await runBlocking { session.findMembers(query: question.query) }
            guard !Task.isCancelled else { return }
            self.found = found
        }
    }

    private var question: Question { Question(query: query, people: account.people.members) }
}

extension People {
    /// How many people have each role, by its ID. Nobody counts who is banned.
    public func roleHolderCounts() -> [String: Int] {
        var counts: [String: Int] = [:]
        for member in members where member.banned != true {
            for role in member.roles { counts[role.id, default: 0] += 1 }
        }
        return counts
    }
}
