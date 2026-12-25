import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ServerBadgesTests {
    @Test(.timeLimit(.minutes(1)))
    func aNewMessageMarksItsServerUntilAllIsRead() async throws {
        try await withProofServer { proof, session in
            let otherSession = try await proof.login(server: .secondary)
            try await proof.waitOnline(session: otherSession)
            let server = session.account().serverId
            let other = otherSession.account().serverId
            let badges = ServerBadges()
            let following = Task { try await badges.follow(try proof.client()) }
            // Nobody read the messages that both servers start with.
            try await eventually { badges[server].hasUnread && badges[other].hasUnread }
            for session in [session, otherSession] { _ = try await session.markAllRead() }
            try await eventually { !badges[server].hasUnread && !badges[other].hasUnread }

            _ = try await proof.publishMessages(server: .primary, channel: 1, count: 1)
            try await eventually { badges[server].hasUnread }
            #expect(!badges[other].hasUnread)
            #expect(badges.elsewhere(than: other).hasUnread)
            #expect(!badges.elsewhere(than: server).hasUnread)

            _ = try await session.markAllRead()
            try await eventually { !badges[server].hasUnread }

            following.cancel()
            try await following.value
        }
    }
}
