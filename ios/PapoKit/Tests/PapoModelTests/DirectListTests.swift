import Observation
import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct DirectListTests {
    /// Everything that Direct looks at, followed as the app does.
    @MainActor
    private struct Direct {
        let accounts: Accounts
        let list = DirectList()
        let open = OpenAccounts()

        var content: DirectContent { list.content(of: accounts, open: open) }
        var ids: [String] { list.conversations.map(\.channelId) }
        var count: String? { list.badge(open: open).count }
    }

    private func withDirect(
        _ proof: FfiProductionProof, body: @MainActor (Direct) async throws -> Void
    ) async throws {
        let direct = Direct(accounts: Accounts(client: try proof.client()))
        #expect(direct.content == .loading)
        let saved = Task { try await direct.accounts.follow() }
        let opening = Task { await direct.open.follow(direct.accounts) }
        let listing = Task { await direct.list.follow(direct.accounts) }
        try await body(direct)
        listing.cancel()
        await listing.value
        opening.cancel()
        await opening.value
        saved.cancel()
        try await saved.value
    }

    // MARK: The list

    @Test(.timeLimit(.minutes(1)))
    func aMessageBringsItsConversationToTheTop() async throws {
        try await withProofServer { proof, session in
            let ids = try await proof.setDirectConversations(server: .primary, members: [1, 2])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 1)
            try await withDirect(proof) { direct in
                try await eventually { direct.ids == ids }
                #expect(direct.list.conversations.map(\.name) == ["member-00001", "member-00002"])
                #expect(direct.list[session.account(), ids[1]]?.name == "member-00002")
                #expect(direct.list[session.account(), "of no conversation"] == nil)

                _ = try await proof.publishDirectMessages(server: .primary, member: 2, count: 1)
                try await eventually { direct.ids == ids.reversed() }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theAccountsShareOneListAndLeaveItWithTheirs() async throws {
        try await withProofServer { proof, session in
            // The conversation with member 1 has the same ID on both servers.
            let ids = try await proof.setDirectConversations(server: .primary, members: [1])
            _ = try await proof.setDirectConversations(server: .secondary, members: [1, 2])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 1)
            _ = try await proof.publishDirectMessages(server: .secondary, member: 2, count: 2)
            try await withDirect(proof) { direct in
                try await eventually { direct.ids == ids }

                let other = try await proof.login(server: .secondary)
                let (mine, theirs) = (session.account(), other.account())
                try await eventually {
                    direct.list.conversations.map(\.account) == [theirs, mine, theirs]
                }
                #expect(direct.list[mine, ids[0]]?.account == mine)
                #expect(direct.list[theirs, ids[0]]?.account == theirs)

                try await session.auth().logout()
                try await eventually {
                    direct.list.conversations.map(\.account) == [theirs, theirs]
                }
                try await other.auth().logout()
                try await eventually { direct.ids.isEmpty }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationThatComesBackOpensOnThePageThatSaidItWasGone() async throws {
        try await withProofServer { proof, session in
            let ids = try await proof.setDirectConversations(server: .primary, members: [1])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 2)
            try await withDirect(proof) { direct in
                try await withVisit(session, ids[0]) { visit, screen in
                    try await eventually { screen.hasDrawn && direct.ids == ids }
                    _ = try await proof.setDirectConversations(server: .primary, members: [])
                    try await proof.disconnectGateway(server: .primary)
                    // It closes for the new list or for a request that the server refuses, whichever
                    // comes first.
                    try await eventually {
                        guard case .closed(let reason) = visit.content(during: nil, isListed: true)
                        else { return false }
                        return direct.ids.isEmpty && !reason.mayPass
                    }

                    _ = try await proof.setDirectConversations(server: .primary, members: [1])
                    try await eventually { direct.ids == ids }
                    visit.listedAgain()
                    try await eventually { visit.content(during: nil, isListed: true) == .messages }
                }
            }
        }
    }

    // MARK: What stands in its place

    @Test(.timeLimit(.minutes(1)))
    func thatThereAreNoneIsSaidOnlyWhenEveryAccountSaidSo() async throws {
        try await withProof { proof in
            try await withDirect(proof) { direct in
                try await eventually { direct.content == .waiting }

                let session = try await proof.login(server: .primary)
                try await eventually { direct.content == .empty }

                let other = try await proof.login(server: .secondary)
                try await other.auth().logout()
                try await eventually { direct.content == .waiting }
                #expect(direct.open[session.account()] != nil)

                _ = try await proof.setDirectConversations(server: .primary, members: [1])
                try await eventually {
                    direct.content == .conversations(direct.list.conversations)
                }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAccountThatCannotHearItsServerIsNotStillLoading() async throws {
        try await withProof { proof in
            let account = try await proof.login(server: .primary).account()
            let other = try await proof.login(server: .secondary).account()
            try await proof.client().shutDown()
            try await proof.setGatewayAvailable(server: .secondary, available: false)
            _ = try await proof.reopened()
            try await withDirect(proof) { direct in
                try await eventually {
                    direct.open[account]?.badges.isComplete == true
                        && direct.open[other]?.facts.connection.trouble == .offline
                }
                #expect(direct.content == .waiting)

                try await proof.setGatewayAvailable(server: .secondary, available: true)
                direct.accounts.reconnectAll()
                try await eventually { direct.content == .empty }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func thatThereAreNoneStaysSaidWhileAnAccountReconnects() async throws {
        try await withProofServer { proof, session in
            try await withDirect(proof) { direct in
                try await eventually { direct.content == .empty }
                var said: [DirectContent] = []
                let listening = Task {
                    for await content in Observations({ direct.content }) { said.append(content) }
                }
                // It asks for the lists anew, is refused once, and tries again.
                let facts = try #require(direct.open[session.account()]).facts
                try await proof.failNextChannelRefresh(server: .primary)
                try await proof.disconnectGateway(server: .primary)
                try await eventually { facts.connection.trouble == .offline }
                try session.reconnect()
                try await eventually { facts.connection.trouble == nil }
                #expect(said.allSatisfy { $0 == .empty })
                listening.cancel()
                await listening.value
            }
        }
    }

    // MARK: What was not read

    @Test(.timeLimit(.minutes(1)))
    func theTabCountsTheUnreadMessagesOfEveryAccountUntilTheyAreRead() async throws {
        try await withProof { proof in
            let ids = try await proof.setDirectConversations(server: .primary, members: [1, 2])
            _ = try await proof.setDirectConversations(server: .secondary, members: [1])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 3)
            _ = try await proof.publishDirectMessages(server: .secondary, member: 1, count: 2)
            try await withDirect(proof) { direct in
                #expect(direct.count == nil)
                let session = try await proof.login(server: .primary)
                try await eventually { direct.count == "3" }
                _ = try await proof.login(server: .secondary)
                try await eventually { direct.count == "5" }

                let conversation = try #require(direct.list[session.account(), ids[0]])
                #expect(direct.open.badge(of: conversation).count == "3")
                try await session.withDrawnConversation(ids[0]) { _, _ in
                    try await eventually { direct.count == "2" }
                }
                #expect(direct.open.badge(of: conversation) == .none)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatThePersonWritesIsNotUnreadAndMovesTheConversationUp() async throws {
        try await withProof { proof in
            let ids = try await proof.setDirectConversations(server: .primary, members: [1, 2])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 1)
            let session = try await proof.login(server: .primary)
            try await withDirect(proof) { direct in
                try await eventually { direct.ids == ids && direct.count == "1" }

                let composer = try Composer(session: session, channelId: ids[1])
                await composer.load()
                composer.editText { $0.edit(to: "hello") }
                composer.send()
                await composer.saveNow()
                #expect(composer.problem == nil)
                try await eventually { direct.ids == ids.reversed() }
                #expect(direct.count == "1")
            }
        }
    }
}
