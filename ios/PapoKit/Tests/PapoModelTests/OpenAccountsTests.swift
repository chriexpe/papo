import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct OpenAccountsTests {
    @Test(.timeLimit(.minutes(1)))
    func aSignedInAccountIsOpenUntilItSignsOut() async throws {
        try await withProofServer { proof, session in
            let accounts = Accounts(client: try proof.client())
            let open = OpenAccounts()
            let following = Task { try await accounts.follow() }
            let opening = Task { await open.follow(accounts) }

            let id = session.account()
            try await eventually { open[id]?.channels.isLoaded == true }
            let account = try #require(open[id])
            try await eventually {
                account.facts.server != nil && account.people[id.userId] != nil
            }

            try await session.auth().logout()
            try await eventually { open[id] == nil }

            opening.cancel()
            await opening.value
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nothingStaysOpenOnceFollowingEnds() async throws {
        try await withProofServer { proof, session in
            let accounts = Accounts(client: try proof.client())
            let open = OpenAccounts()
            let following = Task { try await accounts.follow() }
            let opening = Task { await open.follow(accounts) }
            try await eventually { open[session.account()] != nil }

            opening.cancel()
            await opening.value
            #expect(open[session.account()] == nil)

            following.cancel()
            try await following.value
        }
    }
}
