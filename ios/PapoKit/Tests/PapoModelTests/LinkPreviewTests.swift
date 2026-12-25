import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct LinkPreviewTests {
    @Test(.timeLimit(.minutes(1)))
    func aCardThatAnAppWroteLeadsNowhere() async throws {
        try await withProof { proof in
            let id = try await proof.prepareEmbedAuthoring(
                server: .primary, channel: 0, scenario: .editable)
            let session = try await proof.login(server: .primary)
            try await session.online()
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { state.messageIds.contains(id) }
                let row = try #require(state.image?.rows.first { $0.id == .message(id) }?.message)

                let first = try #require(row.previews.first)
                let card = try #require(first.card)
                #expect(card.title == "first custom" && card.head == .site(author: "author"))
                // The other field has no value to show.
                #expect(card.fields.map(\.label) == ["first"])
                #expect(card.textLines == 2 && card.quoteLines == 3)
                #expect(first.page == nil && card.address == nil && card.site.host == nil)
                #expect(!row.hidesText && !row.text[.inCard].blocks.isEmpty)

                following.cancel()
                try await following.value
            }
        }
    }
}
