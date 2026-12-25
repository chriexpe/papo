import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct EmojiShelfTests {
    /// Lends an account whose server has the emoji `names`.
    private func withAccount(
        emoji names: [String], body: @MainActor (OpenAccount) async throws -> Void
    ) async throws {
        try await withProofServer { _, session in
            for name in names { try await session.createEmoji(name) }
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            try await eventually {
                account.emojis.all.count == names.count && !account.quickReactions.emoji.isEmpty
            }
            try await body(account)
            following.cancel()
            await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theServersEmojiComeBeforeThoseOfEveryDevice() async throws {
        try await withAccount(emoji: ["cat", "dog"]) { account in
            let shelf = EmojiShelf(of: account)
            // Nothing was used yet, so there is no section for it.
            #expect(shelf.rows.sections.first == .server)
            #expect(
                shelf.rows.sections.dropFirst()
                    == [
                        .category(.smileysAndPeople), .category(.animalsAndNature),
                        .category(.foodAndDrink), .category(.activities),
                        .category(.travelAndPlaces), .category(.objects), .category(.symbols),
                        .category(.flags),
                    ])
            #expect(shelf.rows.rows[1].emoji == account.emojis.all.map { .custom(emojiId: $0.id) })
            #expect(account.emojis.all.map(\.name) == ["cat", "dog"])
            #expect(shelf.rows.rows[3].emoji.first == .unicode(glyph: "😀"))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFavoriteChosenInAPanelHasItsSectionInTheNextOne() async throws {
        try await withAccount(emoji: ["cat", "dog"]) { account in
            let open = EmojiShelf(of: account)
            let dog = account.emojis.all[1]
            try await account.session.favoriteSticker(
                emojiId: dog.id, name: dog.name, favorite: true)
            try await eventually { !account.quickReactions.favorites.isEmpty }
            #expect(open.rows.sections.first == .server)

            let next = EmojiShelf(of: account)
            #expect(next.rows.sections.prefix(2) == [.favorites, .server])
            #expect(next.rows.rows[1].emoji == [.custom(emojiId: dog.id)])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSearchFindsTheServersEmojiFirstAndKnowsBothLanguages() async throws {
        try await withAccount(emoji: ["gatinho", "dog"]) { account in
            let shelf = EmojiShelf(of: account)
            shelf.query = "gat"
            #expect(shelf.isSearching)
            #expect(shelf.rows.sections == [.found])
            let found = shelf.rows.rows.flatMap(\.emoji)
            #expect(found.first == .custom(emojiId: account.emojis.all[0].id))
            #expect(found.contains(.unicode(glyph: "🐈")))

            shelf.query = " cat "
            #expect(shelf.rows.rows.flatMap(\.emoji).contains(.unicode(glyph: "🐈")))
            shelf.query = "nothing is called this"
            #expect(shelf.rows.rows.isEmpty)
            shelf.query = "  "
            #expect(!shelf.isSearching)
            #expect(shelf.rows.sections.first == .server)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatWasReactedWithIsAtTheTopOfTheNextPanel() async throws {
        try await withReactions { conversation in
            let account = OpenAccount(conversation.session)
            let following = Task { await account.follow() }
            try await eventually { !account.quickReactions.emoji.isEmpty }
            let crab = FfiReactionEmoji.unicode(glyph: "🦀")
            let row = try #require(conversation.row)
            try await conversation.session.addReaction(crab, on: row)
            try await eventually { !account.quickReactions.mostUsed.isEmpty }

            let shelf = EmojiShelf(of: account)
            #expect(shelf.rows.sections.first == .mostUsed)
            #expect(shelf.rows.rows[1].emoji == [crab])
            following.cancel()
            await following.value
        }
    }
}

extension FfiSession {
    /// Its picture is the smallest there is: one transparent pixel, as the server takes it.
    func createEmoji(_ name: String) async throws {
        let pixel =
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
        _ = try await operations().createEmoji(
            request: FfiCreateEmojiRequest(name: name, imageBlob: pixel, format: "png"))
    }
}
