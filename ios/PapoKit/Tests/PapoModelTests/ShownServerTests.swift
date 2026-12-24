import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ShownServerTests {
    @Test(.timeLimit(.minutes(1)))
    func theServerOfLastTimeIsShownAgain() async throws {
        try await withProofServer { proof, first in
            _ = try await proof.login(server: .secondary)
            let client = try proof.client()
            let accounts = Accounts(client: client)
            let following = Task { try await accounts.follow() }
            try await eventually { accounts.sessions.count == 2 }

            let shown = ShownServer(client: client, accounts: accounts)
            #expect(shown.server == accounts.servers[0])
            shown.show(accounts.servers[0].id)
            shown.show(accounts.servers[1].id)
            #expect(shown.server == accounts.servers[1])
            #expect(shown.session === accounts.sessions[try #require(shown.account).id])
            await shown.saved()

            let later = ShownServer(client: client, accounts: accounts)
            await later.restore()
            #expect(later.server == accounts.servers[1])

            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChoiceMadeWhileTheLastOneIsReadStays() async throws {
        try await withProofServer { proof, _ in
            _ = try await proof.login(server: .secondary)
            let client = try proof.client()
            let accounts = Accounts(client: client)
            let following = Task { try await accounts.follow() }
            try await eventually { accounts.sessions.count == 2 }
            try await client.rememberPlace(place: .server(serverId: accounts.servers[1].id))

            let shown = ShownServer(client: client, accounts: accounts)
            let restoring = Task { await shown.restore() }
            shown.show(accounts.servers[0].id)
            await restoring.value
            #expect(shown.server == accounts.servers[0])

            following.cancel()
            try await following.value
        }
    }
}
