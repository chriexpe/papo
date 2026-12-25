import PapoFFI
import Testing

@testable import PapoModel

/// Unlike the original of a reply, a pinned message brings its place in the history along.
@MainActor
@Suite(.serialized) struct GoingToPinnedMessagesTests {
    /// The channel, and a pinned message of it that is not among the newest ones.
    private func withFarPin(
        body:
            @MainActor (FfiProductionProof, FfiSession, _ channelId: String, _ pinned: MessageRow)
            async throws -> Void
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
            try await body(proof, session, channel, pinned)
        }
    }

    /// Goes to `pinned` before the visit has any messages to show.
    private func goingWhileItOpens(
        to pinned: MessageRow, in channel: String, _ session: FfiSession,
        body: @MainActor (ConversationVisit, VisitScreen) async throws -> Void
    ) async throws {
        try await withVisit(session, channel) { visit, screen in
            // The visit starts, and only then does what it started get its turn.
            await Task.yield()
            #expect(visit.stage == nil)
            visit.goToPinned(pinned)
            try await body(visit, screen)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func oneIsFoundInHistoryThatIsNotOnThisDevice() async throws {
        try await withFarPin { _, session, channel, pinned in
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
        try await withFarPin { _, session, channel, pinned in
            try await goingWhileItOpens(to: pinned, in: channel, session) { visit, screen in
                try await eventually { screen.place == .at(.message(pinned.id)) }
                #expect(visit.stage?.opening == .message(pinned.id) && visit.lit == pinned.id)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func callingItOffBeforeAnyMessagesShowOpensAtTheNewest() async throws {
        try await withFarPin { _, session, channel, pinned in
            try await goingWhileItOpens(to: pinned, in: channel, session) { visit, screen in
                visit.cancelJourney()
                #expect(visit.journey == nil)
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .newest && visit.failedJourney == nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func oneThatIsGoneIsToldAndTheConversationOpensAtTheNewest() async throws {
        try await withFarPin { proof, session, channel, pinned in
            #expect(try await proof.deleteMessage(server: .primary, id: pinned.id))
            try await goingWhileItOpens(to: pinned, in: channel, session) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .newest && visit.failedJourney == .pinned)
            }
        }
    }
}
