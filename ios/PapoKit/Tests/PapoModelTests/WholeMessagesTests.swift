import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct WholeMessagesTests {
    /// As `withSearch`, once the SDK has the newest page of both channels with messages. It reads them
    /// by itself after it connected: they would count as well, or be held in place of another.
    private func withQuietSearch(
        body: @MainActor (SearchField) async throws -> Void
    ) async throws {
        try await withSearch { field in
            try await eventually {
                try await field.proof.requestCounts(server: .primary).historyRows == 160
            }
            try await body(field)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aResultOnTheScreenGetsTheFilesAndCardsThatTheServerDoesNotTellOf() async throws {
        try await withQuietSearch { field in
            let pictures = try await field.proof.publishPictures(
                server: .primary, channel: 0, pictures: [.test("one.png"), .test("two.png")])
            let link = try await field.proof.publishLinkCard(
                server: .primary, channel: 0, card: .post, pictures: [], face: .face)
            try await field.find([pictures, link])
            #expect(field.found.hits.map(\.id) == [link, pictures])
            let bare = field.account.message(of: field.found.hits[1])
            #expect(bare.blocks.isEmpty && bare.attachments.isEmpty)
            #expect(field.found.hits.map(\.extent) == [.words, .words])

            for hit in field.found.hits { field.found.reached(hit) }
            try await eventually { field.extents == [.whole, .whole] }
            let whole = field.found.hits.map(field.account.message(of:))
            #expect(whole[0].previews.count == 1 && whole[1].attachments.count == 2)
            // It is still the same message at the same place.
            #expect(whole.map(\.id) == [link, pictures])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyWhatIsOnTheScreenIsLookedForAndTwoAtATime() async throws {
        try await withQuietSearch { field in
            let messages = try await field.proof.publishMessages(
                server: .primary, channel: 0, count: 4)
            try await field.find(messages)
            let before = try await field.historyPages()
            let first = try await field.proof.holdHistory(server: .primary, channel: 0)
            let second = try await field.proof.holdHistory(server: .primary, channel: 0)
            for hit in field.found.hits.prefix(3) { field.found.reached(hit) }
            try await first.started()
            try await second.started()
            #expect(try await field.historyPages() == before + 2)

            first.release()
            second.release()
            try await eventually { field.extents.prefix(3).allSatisfy { $0 == .whole } }
            #expect(field.extents.last == .words)
            #expect(try await field.historyPages() == before + 3)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSearchFurtherBackWaitsWhileItsResultIsOffTheScreenAndThenGoesOn() async throws {
        try await withQuietSearch { field in
            let near = try await field.proof.publishMessages(
                server: .primary, channel: 1, count: 1)
            // Four pages are read in a turn, and this one is on the sixth.
            let far = try await field.proof.publishMessages(
                server: .primary, channel: 0, count: 1)
            _ = try await field.proof.prepareSearch(server: .primary, channel: 0, count: 550)
            try await field.find(near + far)
            let before = try await field.historyPages()
            let hit = try #require(field.found.hits.first { $0.id == far[0] })
            let other = try #require(field.found.hits.first { $0.id == near[0] })

            let hold = try await field.proof.holdHistory(server: .primary, channel: 0)
            // Shown twice for a moment, as when the results get another layout.
            field.found.reached(hit)
            field.found.reached(hit)
            try await hold.started()
            field.found.left(hit)
            field.found.left(hit)
            hold.release()
            try await eventually { try await field.historyPages() == before + 4 }
            field.found.reached(other)
            try await eventually { field.extent(of: near[0]) == .whole }
            #expect(field.extent(of: far[0]) == .words)
            #expect(try await field.historyPages() == before + 5)

            field.found.reached(hit)
            try await eventually { field.extent(of: far[0]) == .whole }
            #expect(try await field.historyPages() == before + 7)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageVeryFarBackIsGivenUpAndOneThatIsGoneToo() async throws {
        try await withQuietSearch { field in
            let far = try await field.proof.publishMessages(
                server: .primary, channel: 0, count: 1)
            _ = try await field.proof.prepareSearch(server: .primary, channel: 0, count: 2100)
            let gone = try await field.proof.publishMessages(
                server: .primary, channel: 1, count: 1)
            try await field.find(far + gone)
            try await field.proof.deleteMessage(server: .primary, id: gone[0])
            let before = try await field.historyPages()

            for hit in field.found.hits { field.found.reached(hit) }
            try await eventually { field.extents == [.onlyWords, .onlyWords] }
            // Of the one twenty pages were read, and of the other its whole short conversation.
            #expect(try await field.historyPages() == before + 21)
            let words = field.found.hits.map(field.account.message(of:)).map(\.blocks.isEmpty)
            #expect(words == [false, false])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNextAnswerKeepsWhatIsWholeAndLooksForWhatIsStillOnTheScreen() async throws {
        try await withQuietSearch { field in
            let messages = try await field.proof.publishMessages(
                server: .primary, channel: 0, count: 3)
            try await field.find(messages)
            field.found.reached(field.found.hits[0])
            field.found.reached(field.found.hits[1])
            try await eventually { field.extents == [.whole, .whole, .words] }

            // The views of the messages stay, so nobody tells of them again.
            let given = try await field.proof.holdHistory(server: .primary, channel: 0)
            field.found.reached(field.found.hits[2])
            try await given.started()
            let again = try await field.proof.holdHistory(server: .primary, channel: 0)
            try await field.find(messages)
            try await again.started()
            #expect(field.extents == [.whole, .whole, .words])
            given.release()
            again.release()
            try await eventually { field.extents == [.whole, .whole, .whole] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aResultThatWasEditedSinceShowsItsNewWords() async throws {
        try await withQuietSearch { field in
            let messages = try await field.proof.publishMessages(
                server: .primary, channel: 0, count: 1)
            try await field.find(messages)
            field.found.reached(field.found.hits[0])
            try await eventually { field.extents == [.whole] }
            try await field.proof.editMessage(
                server: .primary, id: messages[0], content: "something else")
            try await field.find(messages)
            #expect(field.account.message(of: field.found.hits[0]).wireText == "something else")
            try await eventually { field.extents == [.whole] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatIsMissingWhenTheConnectionIsLostIsFoundOverTheNextOne() async throws {
        try await withQuietSearch { field in
            let messages = try await field.proof.publishMessages(
                server: .primary, channel: 0, count: 2)
            try await field.find(messages)
            field.found.reached(field.found.hits[0])
            try await eventually { field.extents == [.whole, .words] }

            let connection = field.account.session.generation()
            try await field.proof.disconnectGateway(server: .primary)
            try await eventually { field.account.session.generation() != connection }
            try await field.account.session.online()
            field.found.reached(field.found.hits[1])
            try await eventually { field.extents == [.whole, .whole] }
            #expect(field.found.hits.map(\.id) == messages.reversed())
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutAConnectionTheResultsStayUntilThereIsOneAgain() async throws {
        try await withQuietSearch { field in
            let messages = try await field.proof.publishMessages(
                server: .primary, channel: 0, count: 1)
            try await field.find(messages)
            try await field.proof.setGatewayAvailable(server: .primary, available: false)
            try await field.proof.disconnectGateway(server: .primary)
            try await eventually { field.account.facts.connection.trouble != nil }
            _ = try await field.asked()
            field.found.reached(field.found.hits[0])
            #expect(field.found.content == .hits && field.extents == [.words])
            #expect(try await field.asked().isEmpty)

            try await field.proof.setGatewayAvailable(server: .primary, available: true)
            try? field.account.session.reconnect()
            try await eventually { field.extents == [.whole] }
        }
    }
}

extension SearchField {
    fileprivate var extents: [SearchHit.Extent] { found.hits.map(\.extent) }

    fileprivate func extent(of messageId: String) -> SearchHit.Extent? {
        found.hits.first { $0.id == messageId }?.extent
    }

    /// Searches with words that nothing was searched for with before, and finds these messages of the
    /// server.
    fileprivate func find(_ messageIds: [String]) async throws {
        try await proof.findMessages(server: .primary, channel: 0, messageIds: messageIds)
        await type(search.text.typed + "a")
        try await answered()
    }

    /// How many pages of messages the server was asked for so far.
    fileprivate func historyPages() async throws -> UInt64 {
        try await proof.requestCounts(server: .primary).historyPages
    }
}
