import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct QuickReactionsTests {
    private let defaults = ["😂", "👍", "❤️", "🔥", "😭"].map(FfiReactionEmoji.unicode)

    @Test(.timeLimit(.minutes(1)))
    func whatTheAccountUsesComesBeforeTheCommonOnes() async throws {
        try await withReactions { conversation in
            let quick = QuickReactions()
            #expect(quick.emoji.isEmpty)
            let following = Task { try await quick.follow(conversation.session) }
            try await eventually { quick.emoji == defaults }
            #expect(quick.mostUsed.isEmpty)

            let crab = FfiReactionEmoji.unicode(glyph: "🦀")
            try await conversation.toggle(crab)
            try await eventually { quick.emoji == [crab] + defaults.dropLast() }
            #expect(quick.mostUsed == [crab])
            following.cancel()
            try await following.value
        }
    }
}
