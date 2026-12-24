import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct AccountsTests {
    @Test(.timeLimit(.minutes(1)))
    func aSavedAccountGetsItsSessionAndLosesItOnSigningOut() async throws {
        try await withProofServer { proof, session in
            let accounts = Accounts(client: try proof.client())
            #expect(!accounts.isLoaded)
            let following = Task { try await accounts.follow() }

            let account = session.account()
            try await eventually { accounts.sessions[account] != nil }
            #expect(accounts.isLoaded)
            #expect(accounts.accounts.map(\.id) == [account])
            #expect(accounts.servers.contains { $0.id == account.serverId })

            try await session.auth().logout()
            try await eventually { accounts.sessions[account] == nil }

            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSecondServersAccountJoinsWithoutDisturbingTheFirst() async throws {
        try await withProofServer { proof, first in
            let accounts = Accounts(client: try proof.client())
            let following = Task { try await accounts.follow() }
            try await eventually { accounts.sessions[first.account()] != nil }
            let kept = try #require(accounts.sessions[first.account()])

            let second = try await proof.login(server: .secondary)
            try await eventually { accounts.sessions.count == 2 }
            #expect(accounts.sessions[second.account()] != nil)
            #expect(accounts.sessions[first.account()] === kept)

            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func followingEndsWhenTheClientShutsDown() async throws {
        try await withProofServer { proof, session in
            let client = try proof.client()
            let accounts = Accounts(client: client)
            let following = Task { try await accounts.follow() }
            try await eventually { accounts.sessions[session.account()] != nil }
            try await client.shutDown()
            // Ended by the SDK, not by a cancelled task: either way of ending is fine.
            _ = await following.result
        }
    }
}
