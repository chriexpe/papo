import PapoFFI
import Testing

@testable import PapoModel

/// What a search found brings its place in the history along, also in a conversation that is opened
/// for it.
@MainActor
@Suite(.serialized) struct GoingToFoundMessagesTests {
    /// The second channel, and a message of it that was found, with this many newer ones after it.
    private func withHit(
        followedBy newer: UInt32 = 60,
        body:
            @MainActor (FfiProductionProof, FfiSession, _ channelId: String, SearchHit)
            async throws -> Void
    ) async throws {
        try await withSearch { field in
            _ = try await field.proof.publishFoundMessages(
                server: .primary, channel: 1, count: 1)
            await field.type("bread")
            try await field.answered()
            let hit = try #require(field.found.hits.first)
            _ = try await field.proof.publishMessages(server: .primary, channel: 1, count: newer)
            try await body(field.proof, field.account.session, field.channels[1], hit)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationOpensAtAMessageThatIsNotAmongTheNewest() async throws {
        try await withHit { _, session, channel, hit in
            try await withVisit(session, channel, at: .found(hit.place)) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .message(hit.id) && visit.lit == hit.id)
                #expect(visit.journey == nil && visit.failedJourney == nil)
                #expect(!visit.isAtNewest)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anOpenConversationGoesThere() async throws {
        try await withHit { _, session, channel, hit in
            try await withVisit(session, channel) { visit, screen in
                try await eventually { screen.hasDrawn }
                visit.goToFound(hit.place)
                try await eventually { screen.place == .at(.message(hit.id)) }
                #expect(visit.lit == hit.id)
                // The newer ones may still be on their way, one after the other.
                try await eventually { !visit.isAtNewest }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageThatIsGoneIsToldAndLeadsToTheNewestOne() async throws {
        try await withHit(followedBy: 3) { proof, session, channel, hit in
            try await session.withDrawnConversation(channel) { window, _ in
                try await eventually { window.timeline.messageIds.contains(hit.id) }
                _ = try await proof.deleteMessage(server: .primary, id: hit.id)
                try await eventually { !window.timeline.messageIds.contains(hit.id) }
            }
            try await withVisit(session, channel, at: .found(hit.place)) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.failedJourney == .found && visit.lit == nil)
                #expect(visit.stage?.opening == .newest && visit.isAtNewest)

                // Nor does a new connection lead there.
                visit.forgetFailedJourney()
                let connection = session.generation()
                try await proof.disconnectGateway(server: .primary)
                try await eventually { session.generation() != connection }
                try await session.online()
                let last = try await proof.publishMessages(server: .primary, channel: 1, count: 1)
                try await eventually {
                    visit.stage?.window.timeline.messageIds.last == last.first
                }
                #expect(visit.journey == nil && visit.failedJourney == nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aReaderWhoCallsItOffStaysAtTheNewestMessage() async throws {
        try await withHit { _, session, channel, hit in
            try await withVisit(session, channel, at: .found(hit.place)) { visit, screen in
                // The visit starts, and only then does what it started get its turn.
                await Task.yield()
                #expect(visit.stage == nil && visit.journey == .found)
                visit.cancelJourney()
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .newest && visit.lit == nil)
                #expect(visit.failedJourney == nil)
            }
        }
    }
}
