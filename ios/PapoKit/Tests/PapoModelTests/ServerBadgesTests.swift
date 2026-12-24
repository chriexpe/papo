import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ServerBadgesTests {
    @Test(.timeLimit(.minutes(1)))
    func aNewMessageMarksItsServerUntilAllIsRead() async throws {
        try await withProofServer { proof, session in
            let other = try await proof.login(server: .secondary)
            let badges = ServerBadges()
            let following = Task { try await badges.follow(try proof.client()) }
            let server = session.account().serverId
            #expect(badges[server] == .none)

            _ = try await proof.publishMessages(server: .primary, channel: 1, count: 1)
            try await eventually { badges[server].hasUnread }
            #expect(!badges[other.account().serverId].hasUnread)
            #expect(badges.elsewhere(than: other.account().serverId).hasUnread)
            #expect(!badges.elsewhere(than: server).hasUnread)

            _ = try await session.markAllRead()
            try await eventually { !badges[server].hasUnread }

            following.cancel()
            try await following.value
        }
    }
}
