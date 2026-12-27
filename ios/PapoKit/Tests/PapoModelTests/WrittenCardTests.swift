import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct WrittenCardTests {
    private func recipe() -> WrittenCard {
        var card = WrittenCard()
        card.title = "Pão de queijo"
        card.text = "For Sunday."
        card.link = " https://example.org/bread "
        card.colour = FfiRgb(red: 0x2E, green: 0x8B, blue: 0x57)
        var field = WrittenCard.Field()
        field.name = "Oven"
        field.value = "180 °C"
        field.isInline = true
        card.fields = [field, WrittenCard.Field()]
        return card
    }

    @Test func whatIsLeftEmptyIsNotSent() {
        let input = recipe().input(files: [])
        #expect(input.title == "Pão de queijo" && input.color == "#2E8B57")
        #expect(input.url == "https://example.org/bread")
        #expect(input.author == nil && input.footer == nil && input.siteName == nil)
        #expect(input.thumbnail == nil && input.image == nil && input.video == nil)
        #expect(input.fields?.map(\.name) == ["Oven"])
        #expect([recipe()].issues(files: []).isEmpty)
        #expect([WrittenCard()].issues(files: []).map(\.part) == [.embed])
    }

    @Test func aCardIsReadBackAsItWasWritten() {
        let input = recipe().input(files: [])
        #expect(WrittenCard(input).input(files: []) == input)
        #expect(FfiRgb(hex: "2E8B57") == nil && FfiRgb(hex: "#2E8B5G") == nil)
    }

    @Test func theKindOfAVideoIsReadFromItsAddress() {
        var card = WrittenCard()
        card.video = "https://example.org/film.webm?x=1"
        #expect(card.videoKind == .webm)
        // As it was, where the address does not say.
        card.video = "https://example.org/film"
        #expect(card.videoKind == .webm && [card].issues(files: []).isEmpty)
    }

    @Test func aCardShowsHowItWillLook() throws {
        let preview = try #require(recipe().preview())
        #expect(preview.card?.title == "Pão de queijo" && preview.card?.fields.count == 1)
        #expect(preview.card?.colour == FfiRgb(red: 0x2E, green: 0x8B, blue: 0x57))
        #expect(WrittenCard().preview() == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func aCardIsStoredWithTheDraftAndSentAlone() async throws {
        try await withComposer { proof, session, writer in
            writer.write([recipe()], insteadOf: [])
            #expect(writer.canSend)
            await writer.saveNow()

            let composer = try proof.composer(session)
            await composer.load()
            #expect(composer.draft.cards.first?.title == "Pão de queijo")
            composer.send()
            try await eventually { !composer.isSending }
            #expect(composer.problem == nil && composer.draft.cards.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aBrokenCardKeepsTheMessageInTheField() async throws {
        try await withComposer { _, _, composer in
            var card = recipe()
            card.link = "bread"
            composer.write([card], insteadOf: [])
            composer.send()
            #expect(composer.problem == .cardsBroken && !composer.isSending)
            #expect(composer.cardIssues.map(\.part) == [.link])
            composer.write([], insteadOf: [card])
            #expect(composer.problem == nil && !composer.canSend)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureOfTheMessageStaysInItsCardUnderAnotherName() async throws {
        try await withComposer { proof, session, composer in
            let photo = try await composer.attached("photo.png", .png)
            #expect(composer.filesForCards.map(\.id) == [photo.id])
            var card = recipe()
            card.image = .file(key: photo.key, name: photo.name)
            composer.write([card], insteadOf: [])
            var options = photo.options
            options.stem = "bread"
            composer.apply(options, to: photo)
            #expect(composer.cardIssues.isEmpty)
            let input = card.input(files: composer.draft.attachments)
            #expect(input.image?.attachmentName == "bread.png")

            options.isSpoiler = true
            composer.apply(options, to: photo)
            #expect(composer.cardIssues.map(\.part) == [.image] && composer.filesForCards.isEmpty)
            // It is stored all the same, with what is written next.
            composer.editText { $0.edit(to: "For Sunday") }
            await composer.saveNow()
            let restored = try proof.composer(session)
            await restored.load()
            #expect(restored.draft.text.text == "For Sunday" && restored.draft.cards.count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anotherFileWithTheSameNameNeverTakesThePlaceOfAPicture() async throws {
        try await withComposer { _, _, composer in
            let photo = try await composer.attached("Photo.png", .png)
            var card = recipe()
            card.image = .file(key: photo.key, name: photo.name)
            composer.write([card], insteadOf: [])
            let other = try await composer.attached("Photo.png", .png)
            #expect(composer.cardIssues.map(\.part) == [.image])
            composer.remove(other)
            #expect(composer.cardIssues.isEmpty)
            composer.remove(photo)
            _ = try await composer.attached("Photo.png", .png)
            #expect(composer.cardIssues.map(\.part) == [.image])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func cardsThatCameBackMeanwhileStay() async throws {
        try await withComposer { _, _, composer in
            let returned = recipe()
            composer.write([returned], insteadOf: [])
            let new = recipe()
            composer.write([new], insteadOf: [])
            #expect(composer.draft.cards.map(\.id) == [returned.id, new.id])
            composer.write([], insteadOf: [returned])
            #expect(composer.draft.cards.map(\.id) == [new.id])
        }
    }

    @Test func aFieldSaysItselfWhatIsWrongWithIt() {
        var field = WrittenCard.Field()
        #expect(field.issues.isEmpty)
        field.value = String(repeating: "x", count: 1025)
        #expect(field.issues.map(\.part) == [.fieldValue])
    }

    /// Runs `body` with the message that `scenario` says, and with what it is read from.
    private func withSentCards(
        _ scenario: FfiProofEmbedAuthoring,
        _ body: @MainActor (FfiSession, TimelineState, MessageRow, String) async throws -> Void
    ) async throws {
        try await withProof { proof in
            let id = try await proof.prepareEmbedAuthoring(
                server: .primary, channel: 0, scenario: scenario)
            let session = try await proof.login(server: .primary)
            try await session.online()
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { state.messageIds.contains(id) }
                let row = try #require(state.image?.rows.first { $0.id == .message(id) }?.message)
                try await body(session, state, row, channel)
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func ownCardsOfASentMessageCanBeWrittenAnew() async throws {
        try await withSentCards(.editable) { session, state, row, channel in
            var cards = try #require(row.writtenCards)
            // The card of its link is the server's.
            #expect(cards.map(\.title).first == "first custom" && cards.count == 2)
            let allowed = FfiMessageActions(
                reply: false, edit: true, react: false, viewReactions: false, pin: nil, delete: nil)
            #expect(row.menu(allowed: allowed).first?.contains(.offer(.editCards)) == true)
            #expect(row.menu(allowed: nil).first?.contains(.offer(.editCards)) == false)

            cards[0].title = "Bread"
            try await session.replaceCards(of: row, now: row, with: cards, channelId: channel)
            try await eventually {
                let now = state.message(row.id)
                return now?.writtenCards?.first?.title == "Bread" && now?.pending == nil
            }
            // Somebody who began before that would undo it.
            let now = try #require(state.message(row.id))
            await #expect(throws: CardsChangedMeanwhile.self) {
                try await session.replaceCards(of: row, now: now, with: [], channelId: channel)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func cardsThatWouldLoseAPictureAreNotOffered() async throws {
        try await withSentCards(.protectedImage) { _, _, row, _ in
            #expect(!row.embeds.isEmpty && row.writtenCards == nil)
        }
    }
}

extension TimelineState {
    fileprivate func message(_ id: String) -> MessageRow? {
        image?.rows.first { $0.id == .message(id) }?.message
    }
}
