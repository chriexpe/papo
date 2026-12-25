import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct CustomEmojisTests {
    @Test(.timeLimit(.minutes(1)))
    func aServersEmojiHasAPictureWhereverAMessageNamesIt() async throws {
        try await withProofServer { proof, session in
            let emojis = CustomEmojis()
            let following = Task { try await emojis.follow(session) }
            try await session.createEmoji("cat")

            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let reading = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                let id = try #require(state.messageIds.last)
                try await proof.editMessage(server: .primary, id: id, content: ":cat:")
                @MainActor func shown() -> MessageText? {
                    state.image?.rows.last { $0.id == .message(id) }?.message?.text[.whole]
                }
                try await eventually { shown()?.isLargeEmoji == true }

                guard case .paragraph(let runs)? = shown()?.blocks.first,
                    let named = runs.emoji.first
                else { throw NeverHappened(line: #line) }
                try await eventually { emojis[named] != nil }
                let emoji = try #require(emojis[named])
                #expect(emoji.name == "cat")
                #expect(try await !session.pictureData(emoji.source).isEmpty)
                #expect(emojis["nothing"] == nil)
                #expect(emojis.written(.custom(emojiId: named)) == ":cat:")
                #expect(emojis.written(.custom(emojiId: "nothing")) == nil)
                #expect(emojis.written(.unicode(glyph: "🦀")) == "🦀")
                #expect(MessageText(emojis.parse(":cat:").blocks()).isLargeEmoji)
                reading.cancel()
                try await reading.value
            }
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEmojiNeedsNoSpaceAroundItsName() async throws {
        try await withProofServer { _, session in
            let emojis = CustomEmojis()
            let following = Task { try await emojis.follow(session) }
            try await session.createEmoji("cat")
            try await eventually { !emojis.all.isEmpty }
            let id = emojis.all[0].id
            for text in ["ab:cat:cd", ":cat::cat:", "10:30:cat:", "🇧🇷:cat:🦀"] {
                guard
                    case .paragraph(let runs)? = MessageText(emojis.parse(text).blocks()).blocks
                        .first
                else { throw NeverHappened(line: #line) }
                #expect(!runs.emoji.isEmpty && runs.emoji.allSatisfy { $0 == id }, "\(text)")
            }
            following.cancel()
            try await following.value
        }
    }
}
