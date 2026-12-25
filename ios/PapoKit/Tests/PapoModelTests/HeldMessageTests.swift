import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct HeldMessageTests {
    /// The newest message, held in a conversation whose whole history is on this device.
    private func withHeldMessage(
        body:
            @MainActor (FfiProductionProof, ConversationVisit, HeldMessage, [String])
            async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let all = try proof.messageIds(server: .primary, channel: 0)
            try await session.withDrawnConversation(channel) { window, screen in
                screen.scroll(to: .oldest)
                try await eventually { window.timeline.messageIds == all }
            }
            try await withVisit(session, channel) { visit, screen in
                try await eventually { screen.hasDrawn }
                let window = try #require(visit.stage?.window)
                let row = try #require(all.last.flatMap(window.message))
                try await body(proof, visit, HeldMessage(row, in: window), all)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aJumpThatArrivesDoesNotTakeTheMessageAway() async throws {
        try await withHeldMessage { _, visit, held, all in
            let window = visit.stage?.window
            #expect(!held.isGone(from: window))
            visit.goToOriginal(all[5])
            try await eventually { visit.stage?.window !== window }
            let other = try #require(visit.stage?.window)
            #expect(other.timeline.image != nil && other.message(held.id) == nil)
            #expect(!held.isGone(from: other))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aJumpThatArrivesDoesNotUndoWhatBecameOfTheMessage() async throws {
        try await withHeldMessage { proof, visit, held, all in
            let window = visit.stage?.window
            #expect(held.row(in: window).reactions.isEmpty)
            try await proof.keepReactions(server: .primary)
            try await proof.react(
                server: .primary, member: 1, messageId: held.id, emoji: .unicode(glyph: "🎉"),
                add: true)
            try await eventually { held.row(in: window).reactions.count == 1 }
            visit.goToOriginal(all[5])
            try await eventually { visit.stage?.window !== window }
            #expect(held.row(in: visit.stage?.window).reactions.count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aDeletedMessageIsGone() async throws {
        try await withHeldMessage { proof, visit, held, _ in
            _ = try await proof.deleteMessage(server: .primary, id: held.id)
            try await eventually { held.isGone(from: visit.stage?.window) }
            #expect(!held.isGone(from: nil), "the conversation is read again")
        }
    }
}
