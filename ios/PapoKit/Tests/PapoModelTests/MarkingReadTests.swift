import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct MarkingReadTests {
    /// Opens the account of a server whose third channel got a message that nobody saw.
    private func withUnreadChannel(
        body: @MainActor (OpenAccount, FfiProductionProof, _ channel: String) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            let channel = proof.channelIds(server: .primary)[2]
            try await eventually { account.channels.channels.contains { $0.id == channel } }
            _ = try await proof.publishMessages(server: .primary, channel: 2, count: 1)
            try await eventually { account.badge(of: channel).hasUnread }
            try await body(account, proof, channel)
            following.cancel()
            await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChannelIsReadWithoutBeingOpened() async throws {
        try await withUnreadChannel { account, _, channel in
            try await account.markRead(channelId: channel)
            try await eventually { !account.badge(of: channel).hasUnread }
            // Nothing is left to mark, which is no failure.
            try await account.markRead(channelId: channel)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNextMessageMakesItUnreadAgain() async throws {
        try await withUnreadChannel { account, proof, channel in
            try await account.markRead(channelId: channel)
            try await eventually { !account.badge(of: channel).hasUnread }
            _ = try await proof.publishMessages(server: .primary, channel: 2, count: 1)
            try await eventually { account.badge(of: channel).hasUnread }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAccountThatIsGoneMarksNothing() async throws {
        try await withUnreadChannel { account, proof, channel in
            try await proof.client().shutDown()
            await #expect(throws: (any Error).self) {
                try await account.markRead(channelId: channel)
            }
        }
    }
}

extension OpenAccount {
    fileprivate func badge(of channelId: String) -> UnreadBadge {
        channels.channels.first { $0.id == channelId }?.badge ?? .none
    }
}
