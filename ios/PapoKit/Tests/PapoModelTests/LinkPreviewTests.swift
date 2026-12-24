import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct LinkPreviewTests {
    @Test(.timeLimit(.minutes(1)))
    func aCardThatAnAppWroteShowsAllItsWords() async throws {
        try await withProof { proof in
            let id = try await proof.prepareEmbedAuthoring(
                server: .primary, channel: 0, scenario: .editable)
            let session = try await proof.login(server: .primary)
            try await proof.waitOnline(session: session)
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { state.messageIds.contains(id) }
                let row = try #require(state.image?.rows.first { $0.id == .message(id) }?.message)

                let first = try #require(row.previews.first)
                let card = try #require(first.card)
                #expect(card.title == "first custom" && card.source == ["author"])
                // The other field has no value to show.
                #expect(card.fields.map(\.label) == ["first"])
                #expect(first.page == nil && card.address == nil)
                #expect(card.textLines == nil && card.quoteLines == nil)
                #expect(!row.hidesText && !row.text.blocks.isEmpty)

                following.cancel()
                try await following.value
            }
        }
    }
}
