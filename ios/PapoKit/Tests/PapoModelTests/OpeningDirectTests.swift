import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct OpeningDirectTests {
    /// The list of direct conversations as the app follows it, and the ID of a seeded member.
    private func withList(
        _ proof: FfiProductionProof, _ session: FfiSession,
        body: @MainActor (DirectList, _ member: String) async throws -> Void
    ) async throws {
        let accounts = Accounts(client: try proof.client())
        let saved = Task { try await accounts.follow() }
        let people = People()
        let knowing = Task { try await people.follow(session) }
        let list = DirectList()
        let listing = Task { await list.follow(accounts) }
        var member: String?
        try await eventually {
            member = people.members.first { $0.username == "member-00001" }?.id
            return member != nil && !accounts.sessions.isEmpty
        }
        try await body(list, member!)
        listing.cancel()
        await listing.value
        knowing.cancel()
        try await knowing.value
        saved.cancel()
        try await saved.value
    }

    @Test(.timeLimit(.minutes(1)))
    func aClosedConversationLeavesDirectAndAMessageBringsItBack() async throws {
        try await withProofServer { proof, session in
            let ids = try await proof.setDirectConversations(server: .primary, members: [1, 2])
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                try await eventually { direct.ids.count == 2 }
                let first = try #require(direct.list[account.id, ids[0]])
                try await direct.list.close(first, of: account.session)
                try await eventually { direct.ids == [ids[1]] }
                #expect(!account.blocks.contains(member))

                _ = try await direct.list.open(with: member, from: account.session)
                try await eventually { Set(direct.ids) == Set(ids) }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationIsThereOnceItCanBeShown() async throws {
        try await withProofServer { proof, session in
            try await withList(proof, session) { list, member in
                let id = try await list.open(with: member, from: session)
                #expect(list[session.account(), id]?.userId == member)
                #expect(try await list.open(with: member, from: session) == id)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func somethingThatHappensMeanwhileDoesNotKeepItOutOfTheList() async throws {
        try await withProofServer { proof, session in
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                let hold = try await proof.holdDirectConversations(server: .primary)
                let opening = Task { try await direct.list.open(with: member, from: session) }
                try await hold.started()
                try await proof.renameFirstChannel(of: account)
                hold.release()
                let id = try await opening.value
                #expect(direct.list[session.account(), id]?.userId == member)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aListedConversationOpensWithoutTheServer() async throws {
        try await withProofServer { proof, session in
            let ids = try await proof.setDirectConversations(server: .primary, members: [1])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 1)
            try await withList(proof, session) { list, member in
                try await eventually { !list.conversations.isEmpty }
                // The server would refuse, but is not asked.
                try await proof.refuseNextDirectConversation(server: .primary)
                #expect(try await list.open(with: member, from: session) == ids[0])
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aListedConversationThatTheServerHidIsReopened() async throws {
        try await withProofServer { proof, session in
            _ = try await proof.setDirectConversations(server: .primary, members: [1])
            try await withList(proof, session) { list, member in
                try await eventually { !list.conversations.isEmpty }
                // Tells nobody.
                _ = try await proof.setDirectConversations(server: .primary, members: [])
                _ = try await list.reopen(with: member, from: session, within: .seconds(10))
                _ = try await session.operations().refreshMetadata(scope: .social)
                #expect(list.conversations.map(\.userId) == [member])
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusalIsNotAFailure() async throws {
        try await withProofServer { proof, session in
            try await withList(proof, session) { list, member in
                try await proof.refuseNextDirectConversation(server: .primary)
                await #expect(throws: OpeningDirectFailure.refused) {
                    try await list.open(with: member, from: session)
                }
                await #expect(throws: OpeningDirectFailure.failed) {
                    try await list.open(with: "nobody", from: session)
                }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationThatIsNeverListedEndsTheWait() async throws {
        try await withProofServer { proof, session in
            try await withList(proof, session) { _, member in
                // Nobody follows this one.
                let deaf = DirectList()
                await #expect(throws: OpeningDirectFailure.failed) {
                    try await deaf.open(with: member, from: session, within: .milliseconds(50))
                }
                let waiting = Task {
                    try await deaf.open(with: member, from: session, within: .seconds(60))
                }
                waiting.cancel()
                await #expect(throws: CancellationError.self) { try await waiting.value }
            }
        }
    }
}
