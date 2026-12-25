import PapoFFI
import Testing

@testable import PapoModel

/// Unlike the original of a reply, a pinned message brings its place in the history along.
@MainActor
@Suite(.serialized) struct GoingToPinnedMessagesTests {
    /// The channel, and a pinned message of it that is not among the newest ones.
    private func withFarPin(
        body:
            @MainActor (FfiSession, _ channelId: String, _ pinned: MessageRow) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let far = try proof.messageIds(server: .primary, channel: 0)[5]
            try await proof.setPinned(server: .primary, messageId: far, isPinned: true)
            let pins = PinnedMessages(of: OpenAccount(session), channelId: channel)
            let following = Task { try await pins.follow() }
            try await eventually { pins.messages?.isEmpty == false }
            let pinned = try #require(pins.messages?.first)
            following.cancel()
            try await following.value
            try await body(session, channel, pinned)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func oneIsFoundInHistoryThatIsNotOnThisDevice() async throws {
        try await withFarPin { session, channel, pinned in
            try await withVisit(session, channel) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.window.timeline.messageIds.contains(pinned.id) == false)

                visit.goToPinned(pinned)
                #expect(visit.journey == .pinned)
                try await eventually { screen.place == .at(.message(pinned.id)) }
                #expect(visit.lit == pinned.id && !visit.isAtNewest)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func oneOpensWhileTheNewestMessagesAreStillOnTheirWay() async throws {
        try await withFarPin { session, channel, pinned in
            try await withVisit(session, channel) { visit, screen in
                // The visit starts to open.
                await Task.yield()
                #expect(visit.stage == nil)

                visit.goToPinned(pinned)
                try await eventually { screen.place == .at(.message(pinned.id)) }
                #expect(visit.stage?.opening == .message(pinned.id) && visit.lit == pinned.id)
            }
        }
    }
}
