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

    @Test(.timeLimit(.minutes(1)))
    func favoritesComeBeforeWhatIsUsedMost() async throws {
        try await withReactions { conversation in
            let session = conversation.session
            for name in ["cat", "dog"] { try await session.createEmoji(name) }
            let emojis = CustomEmojis()
            let quick = QuickReactions()
            let following = Task { try await emojis.follow(session) }
            let ranking = Task { try await quick.follow(session) }
            try await eventually { emojis.all.count == 2 && quick.emoji == defaults }
            let cat = emojis.all[0]
            let dog = emojis.all[1]

            try await conversation.toggle(.custom(emojiId: dog.id))
            try await eventually { quick.emoji.first == .custom(emojiId: dog.id) }
            try await session.favoriteSticker(emojiId: cat.id, name: cat.name, favorite: true)
            try await eventually { quick.favorites == [.custom(emojiId: cat.id)] }
            #expect(
                quick.emoji == [.custom(emojiId: cat.id), .custom(emojiId: dog.id)]
                    + defaults.prefix(3))

            // One that is both is there once, and the newest favorite leads.
            try await session.favoriteSticker(emojiId: dog.id, name: dog.name, favorite: true)
            try await eventually { quick.favorites.count == 2 }
            #expect(quick.favorites == [.custom(emojiId: dog.id), .custom(emojiId: cat.id)])
            #expect(quick.emoji == quick.favorites + defaults.prefix(3))

            try await session.favoriteSticker(emojiId: cat.id, name: cat.name, favorite: false)
            try await eventually { quick.favorites == [.custom(emojiId: dog.id)] }
            following.cancel()
            ranking.cancel()
            try await following.value
            try await ranking.value
        }
    }
}
