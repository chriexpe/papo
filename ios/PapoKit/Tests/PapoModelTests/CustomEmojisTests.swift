import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct CustomEmojisTests {
    /// The smallest picture there is: one transparent pixel, as the server takes it.
    private let pixel =
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

    @Test(.timeLimit(.minutes(1)))
    func aServersEmojiHasAPictureWhereverAMessageNamesIt() async throws {
        try await withProofServer { proof, session in
            let emojis = CustomEmojis()
            let following = Task { try await emojis.follow(session) }
            _ = try await session.operations().createEmoji(
                request: FfiCreateEmojiRequest(name: "cat", imageBlob: pixel, format: "png"))

            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let reading = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                let id = try #require(state.messageIds.last)
                try await proof.editMessage(server: .primary, id: id, content: ":cat:")
                @MainActor func shown() -> MessageText? {
                    state.image?.rows.last { $0.id == .message(id) }?.message?.text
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
                #expect(MessageText(emojis.parse(":cat:").blocks()).isLargeEmoji)
                reading.cancel()
                try await reading.value
            }
            following.cancel()
            try await following.value
        }
    }
}
