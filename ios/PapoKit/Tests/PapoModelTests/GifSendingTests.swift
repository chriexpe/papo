import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct GifSendingTests {
    /// A composer beside its conversation, and the GIFs of its account.
    @MainActor
    private struct Place {
        let proof: FfiProductionProof
        let session: FfiSession
        let window: ConversationWindow
        let composer: Composer
        let favorites: FavoriteGifs

        /// Keeps a GIF of the server's as a favorite and gives the copy.
        func copy() async throws -> LibraryGif {
            let source = try await proof.ownedGifSource(
                server: .primary, relay: false, variant: 7)
            try await favorites.set(.file(source, title: "wave.gif"), isFavorite: true)
            try await eventually { !favorites.all.isEmpty }
            return favorites.all[0]
        }

        /// The row of the message after the one that is newest now, once the server has it.
        func arrival(after sending: () async throws -> Void) async throws -> MessageRow {
            let before = window.newestMessage?.id
            try await sending()
            try await eventually {
                window.newestMessage.map { $0.id != before && $0.pending == nil } ?? false
            }
            return try #require(window.newestMessage)
        }
    }

    private func withPlace(body: @MainActor (Place) async throws -> Void) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, _ in
                let composer = try Composer(session: session, channelId: channel)
                await composer.load()
                let favorites = FavoriteGifs(session)
                let following = Task { try await favorites.follow() }
                try await body(
                    Place(
                        proof: proof, session: session, window: window, composer: composer,
                        favorites: favorites))
                await composer.saveNow()
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aGifFromGiphyGoesAsItsLinkAndWhatIsWrittenStays() async throws {
        try await withPlace { place in
            place.composer.editText { $0.edit(to: "half a thought") }
            await place.composer.saveNow()
            let row = try await place.arrival {
                #expect(await place.composer.send(.giphy(.test("abc123"))) == .admitted)
            }
            #expect(row.wireText.contains("abc123") && row.reply == nil)
            #expect(place.composer.draft.text.text == "half a thought")
            let stored = try await place.session.outgoing()
                .draft(channelId: place.composer.channelId)
            #expect(stored?.body.message.content == "half a thought")
            // It is among the ones that were sent last.
            try await eventually { place.favorites.recent.map(\.id) == [.giphy("abc123")] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anOwnCopyGoesAsAFileAndAnswersWhatIsBeingAnswered() async throws {
        try await withPlace { place in
            let copy = try await place.copy()
            let original = try #require(place.window.newestMessage)
            place.composer.editText { $0.edit(to: "more later") }
            place.composer.answer(original, notifying: false)
            let row = try await place.arrival {
                #expect(await place.composer.send(copy) == .admitted)
            }
            #expect(row.wireText.isEmpty && row.reply?.messageId == original.id)
            #expect(row.attachments.map(\.originalFileName) == ["wave.gif"])
            // The answer ended with it, and the text did not go.
            #expect(place.composer.draft.reply == nil)
            #expect(place.composer.draft.text.text == "more later")
            try await eventually { place.favorites.recent.map(\.id) == [copy.id] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aGifComesAfterTheMessageThatWasSentBeforeIt() async throws {
        try await withPlace { place in
            place.composer.editText { $0.edit(to: "look at this") }
            place.composer.send()
            #expect(await place.composer.send(.giphy(.test("abc123"))) == .admitted)
            place.composer.editText { $0.edit(to: "and?") }
            place.composer.send()
            @MainActor func sent() -> [String] {
                let rows = place.window.timeline.image?.rows.compactMap(\.message) ?? []
                return rows.suffix(3).filter { $0.isOwn && $0.pending == nil }.map(\.wireText)
            }
            try await eventually { sent().count == 3 }
            #expect(sent()[0] == "look at this" && sent()[2] == "and?")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aGifThatCannotBeSentLeavesTheAnswerAsItWas() async throws {
        try await withPlace { place in
            let original = try #require(place.window.newestMessage)
            place.composer.answer(original, notifying: true)
            let answer = place.composer.draft.reply
            let gone = FfiOwnedGif(
                id: UUID().uuidString.lowercased(), title: "gone.gif", sizeBytes: 35, width: 1,
                height: 1, animated: false)
            #expect(await place.composer.send(.own(gone)) == .notAdmitted)
            #expect(answer != nil && place.composer.draft.reply == answer)
            #expect(place.window.newestMessage?.id == original.id)
        }
    }

    /// The outbox has it then, and the row offers what can be done.
    @Test(.timeLimit(.minutes(1)))
    func aGifThatTheServerDidNotTakeStaysInTheConversation() async throws {
        try await withPlace { place in
            let copy = try await place.copy()
            try await place.proof.failNextOwnedGifSend(server: .primary)
            #expect(await place.composer.send(copy) == .admitted)
            try await eventually {
                place.window.timeline.image?.rows.last?.message?.sendState?.needsDecision == true
            }
            #expect(place.favorites.recent.isEmpty)
        }
    }
}
