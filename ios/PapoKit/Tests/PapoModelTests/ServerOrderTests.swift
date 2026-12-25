import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ServerOrderTests {
    private struct Setup {
        let client: FfiClient
        let accounts: Accounts
        /// The three saved servers, in the order in which they were added.
        let ids: [String]
        /// Of a server that is not saved yet.
        let otherAddress: String

        /// The order that the SDK has.
        var stored: [String] {
            client.observeServers().snapshot().servers.map(\.id)
        }

        @MainActor var shown: [String] { accounts.servers.map(\.id) }

        func add(_ address: String) async throws -> String {
            try await client.addServer(address: address, addedAtUs: 1).id
        }
    }

    /// A client starts with two servers. The others are those of a second one.
    private func withServers(body: @MainActor (Setup) async throws -> Void) async throws {
        try await withProof(messages: 1) { others in
            let addresses = try others.client().observeServers().snapshot().servers.map(\.address)
            try await withProof(messages: 1) { proof in
                let client = try proof.client()
                _ = try await client.addServer(address: addresses[0], addedAtUs: 1)
                let accounts = Accounts(client: client)
                let following = Task { try await accounts.follow() }
                try await eventually { accounts.servers.count == 3 }
                try await body(
                    Setup(
                        client: client, accounts: accounts, ids: accounts.servers.map(\.id),
                        otherAddress: addresses[1]))
                following.cancel()
                // It has failed already where the client was shut down.
                _ = await following.result
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNewOrderShowsAtOnceAndIsStored() async throws {
        try await withServers { setup in
            let order = [setup.ids[2], setup.ids[0], setup.ids[1]]
            let storing = setup.accounts.arrangeServers(order)
            #expect(setup.shown == order)
            #expect(setup.stored == setup.ids)
            try await storing.value
            #expect(setup.shown == order)
            #expect(setup.stored == order)
        }
    }

    /// Nothing holds the client afterwards, which would keep its files open.
    private func turnRoundAndShutDown(_ proof: FfiProductionProof) async throws -> [String] {
        let client = try proof.client()
        let order: [String] = client.observeServers().snapshot().servers.map(\.id).reversed()
        try await Accounts(client: client).arrangeServers(order).value
        try await client.shutDown()
        return order
    }

    @Test(.timeLimit(.minutes(1)))
    func theOrderIsStillThereWhenTheAppStartsAgain() async throws {
        try await withProof(messages: 1) { proof in
            let order = try await turnRoundAndShutDown(proof)
            let accounts = Accounts(client: try await proof.reopened())
            let following = Task { try await accounts.follow() }
            try await eventually { accounts.isLoaded }
            #expect(accounts.servers.map(\.id) == order)
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anOrderThatCannotBeStoredGoesBack() async throws {
        try await withServers { setup in
            try await setup.client.shutDown()
            let storing = setup.accounts.arrangeServers(setup.ids.reversed())
            await #expect(throws: (any Error).self) { try await storing.value }
            #expect(setup.shown == setup.ids)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func ofSeveralMovesTheLastOneCounts() async throws {
        try await withServers { setup in
            let (a, b, c) = (setup.ids[0], setup.ids[1], setup.ids[2])
            let moves = [[b, a, c], [b, c, a], [a, b, c]].map(setup.accounts.arrangeServers)
            for move in moves { try await move.value }
            #expect(setup.shown == [a, b, c])
            #expect(setup.stored == [a, b, c])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func afterAMoveTheListOfTheSdkShowsAgain() async throws {
        try await withServers { setup in
            let (a, b, c) = (setup.ids[0], setup.ids[1], setup.ids[2])
            try await setup.accounts.arrangeServers([c, a, b]).value
            try await setup.client.reorderServers(serverIds: [b, a, c])
            try await eventually { setup.shown == [b, a, c] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatCameSinceTheOrderWasMadeFollowsAtTheEnd() async throws {
        try await withServers { setup in
            let added = try await setup.add(setup.otherAddress)
            try await setup.accounts.arrangeServers(setup.ids.reversed()).value
            let order = setup.ids.reversed() + [added]
            #expect(setup.stored == order)
            try await eventually { setup.shown == order }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatGoesMeanwhileIsLeftOut() async throws {
        try await withServers { setup in
            let (a, b, c) = (setup.ids[0], setup.ids[1], setup.ids[2])
            let removal = Task { try await setup.client.removeServer(serverId: b) }
            let move = setup.accounts.arrangeServers([c, b, a])
            try await removal.value
            try await move.value
            #expect(setup.stored == [c, a])
            try await eventually { setup.shown == [c, a] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aStepLeadsNowhereAtTheEndsOfTheList() async throws {
        try await withServers { setup in
            let (a, b, c) = (setup.ids[0], setup.ids[1], setup.ids[2])
            let accounts = setup.accounts
            #expect(accounts.order(moving: a, .up) == nil)
            #expect(accounts.order(moving: a, .down) == [b, a, c])
            #expect(accounts.order(moving: c, .up) == [a, c, b])
            #expect(accounts.order(moving: c, .down) == nil)
            #expect(accounts.order(moving: "gone", .up) == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theServerThatChatsShowsStaysWhenAnotherOneBecomesTheFirst() async throws {
        try await withServers { setup in
            let shown = ShownServer(client: setup.client, accounts: setup.accounts)
            #expect(shown.server?.id == setup.ids[0])
            shown.stay()
            try await setup.accounts.arrangeServers(setup.ids.reversed()).value
            #expect(shown.server?.id == setup.ids[0])
            await shown.saved()
        }
    }
}
