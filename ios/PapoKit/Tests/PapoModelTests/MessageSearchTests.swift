import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct MessageSearchTests {
    @Test(.timeLimit(.minutes(1)))
    func onlyWhatIsStillThereAfterAPauseIsSearchedFor() async throws {
        try await withSearch { field in
            let found = try await field.proof.prepareSearch(
                server: .primary, channel: 1, count: 2)
            for typed in ["b", "br", "bread"] { field.search.write(SearchText(typing: typed)) }
            #expect(field.found.content == .searching)
            try await field.answered()
            #expect(try await field.asked().map(\.text) == ["bread"])
            // The newest first.
            #expect(field.found.hits.map(\.id) == found.reversed())
            #expect(field.found.count == .exact(count: 2))
            let hit = field.found.hits[0]
            #expect(hit.channelId == field.channels[1])
            #expect(hit.channelName == "boundary-channel-0001")
            let row = field.account.message(of: hit)
            #expect(row.sentAt != nil && !row.blocks.isEmpty)
            #expect(field.account.people.author(of: row).name == "member-00000")

            // The same question again.
            await field.type("bread ")
            field.search.submit()
            #expect(field.found.content == .hits)
            #expect(try await field.asked() == [])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theSearchKeyDoesNotWaitForThePause() async throws {
        try await withSearch(pause: .seconds(3600)) { field in
            await field.type("bread")
            field.search.submit()
            try await field.answered()
            #expect(field.found.content == .noMatches && field.found.count == nil)
            #expect(try await field.asked().count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatWasFoundStaysUntilTheNextAnswerIsThere() async throws {
        try await withSearch { field in
            _ = try await field.proof.prepareSearch(server: .primary, channel: 0, count: 2)
            await field.type("bread")
            try await field.answered()

            let hold = try await field.proof.holdNextSearch(server: .primary)
            await field.type("breads")
            try await hold.started()
            #expect(field.found.content == .hits && field.found.isOutdated)
            hold.release()
            try await field.answered()
            #expect(field.found.content == .hits && field.found.hits.count == 2)

            // An open quote asks nothing yet, and an unknown name can find nothing.
            await field.type("\"bread and")
            #expect(field.found.content == .hits && !field.found.isOutdated)
            await field.type("from:nobody bread")
            #expect(field.found.content == .noMatches && field.found.hits.isEmpty)
            await field.type("")
            #expect(field.found.content == .nothing && field.search.offer != nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAnswerThatComesTooLateIsNotShown() async throws {
        try await withSearch { field in
            _ = try await field.proof.prepareSearch(server: .primary, channel: 0, count: 2)
            let hold = try await field.proof.holdNextSearch(server: .primary)
            await field.type("bread")
            try await hold.started()
            await field.type("")
            hold.release()
            // The next answer comes after the late one.
            _ = try await field.proof.prepareSearch(server: .primary, channel: 0, count: 1)
            await field.type("butter")
            #expect(field.found.hits.isEmpty)
            try await field.answered()
            #expect(field.found.hits.count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNextPageComesNearTheEndAndIsAskedForAgainAfterAFailure() async throws {
        try await withSearch { field in
            let found = try await field.proof.prepareSearch(
                server: .primary, channel: 0, count: 120)
            await field.type("bread")
            try await field.answered()
            let first = field.found.hits.count
            #expect(first < found.count && field.found.count == .atLeast(count: UInt64(first)))

            field.found.reached(field.found.hits[0])
            #expect(field.found.paging == .idle)
            try await field.proof.failNextSearch(server: .primary)
            field.found.reached(field.found.hits[first - 10])
            #expect(field.found.paging == .loading)
            try await eventually { field.found.paging == .failed }
            // Coming by again doesn't ask again.
            field.found.reached(field.found.hits[first - 1])
            #expect(field.found.paging == .failed && field.found.hits.count == first)

            while field.found.hits.count < found.count {
                let before = field.found.hits.count
                field.found.loadMore()
                try await eventually { field.found.paging == .idle }
                try #require(field.found.hits.count > before)
            }
            #expect(field.found.hits.map(\.id) == found.reversed())
            #expect(field.found.count == .exact(count: UInt64(found.count)))
            field.found.reached(try #require(field.found.hits.last))
            #expect(field.found.paging == .idle)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFailureIsToldAndTheSameSearchCanBeTriedAgain() async throws {
        try await withSearch { field in
            _ = try await field.proof.prepareSearch(server: .primary, channel: 0, count: 1)
            try await field.proof.failNextSearch(server: .primary)
            await field.type("bread")
            try await field.answered()
            #expect(field.found.content == .failed)
            field.found.retry()
            #expect(field.found.content == .searching)
            try await field.answered()
            #expect(field.found.content == .hits)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func hitsWhosePagesANewerSearchEndedAreLookedForAgain() async throws {
        try await withSearch { field in
            let found = try await field.proof.prepareSearch(
                server: .primary, channel: 0, count: 120)
            await field.type("bread")
            try await field.answered()
            let first = field.found.hits.count
            #expect(first < found.count)

            // The SDK goes on only with the search that was sent last, and this one is given up.
            let hold = try await field.proof.holdNextSearch(server: .primary)
            await field.type("breads")
            try await hold.started()
            await field.type("bread \"and")
            hold.release()
            #expect(field.found.content == .hits && !field.found.isOutdated)
            field.found.loadMore()
            #expect(field.found.paging == .idle)

            _ = try await field.asked()
            await field.type("bread")
            try await field.answered()
            #expect(try await field.asked().map(\.text) == ["bread"])
            field.found.loadMore()
            try await eventually { field.found.paging != .loading }
            #expect(field.found.paging == .idle && field.found.hits.count > first)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFailureGoesWithTheQuestionThatFailed() async throws {
        try await withSearch { field in
            try await field.proof.failNextSearch(server: .primary)
            await field.type("bread")
            try await field.answered()
            #expect(field.found.content == .failed)
            // Nothing is asked for now that could be tried again.
            await field.type("bread \"and")
            #expect(field.found.content == .nothing)
            await field.type("bread")
            try await field.answered()
            #expect(field.found.content == .noMatches)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConnectionThatComesBackBringsTheAnswerByItself() async throws {
        try await withSearch { field in
            _ = try await field.proof.prepareSearch(server: .primary, channel: 0, count: 120)
            await field.type("bread")
            try await field.answered()
            let first = field.found.hits.count

            // The next page goes on from an answer that came over the lost connection.
            let connection = field.account.session.generation()
            try await field.proof.disconnectGateway(server: .primary)
            try await eventually { field.account.session.generation() != connection }
            try await field.account.session.online()
            let found = try await field.proof.prepareSearch(
                server: .primary, channel: 0, count: 120)
            field.found.loadMore()
            try await eventually { field.found.hits.first?.id == found.last }
            #expect(field.found.hits.count == first && field.found.paging == .idle)
            field.found.loadMore()
            try await eventually { field.found.hits.count > first }
            let shown = field.found.hits.map(\.id)
            #expect(shown == Array(found.reversed().prefix(shown.count)))

            try await field.proof.setGatewayAvailable(server: .primary, available: false)
            try await field.proof.disconnectGateway(server: .primary)
            try await eventually { field.account.facts.connection.trouble != nil }
            try await field.proof.failNextSearch(server: .primary)
            await field.type("butter")
            try await field.answered()
            #expect(field.found.content == .failed)
            try await field.proof.setGatewayAvailable(server: .primary, available: true)
            try? field.account.session.reconnect()
            try await eventually { field.found.content == .hits }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAnswerThatIsAskedForAgainReachesAsFarAsTheLastOne() async throws {
        try await withSearch { field in
            let found = try await field.proof.prepareSearch(
                server: .primary, channel: 0, count: 250)
            await field.type("bread")
            try await field.answered()
            let first = field.found.hits.count
            field.found.loadMore()
            try await eventually { field.found.hits.count > first }
            let shown = field.found.hits.map(\.id)
            try #require(shown.count < found.count)

            let connection = field.account.session.generation()
            try await field.proof.disconnectGateway(server: .primary)
            try await eventually { field.account.session.generation() != connection }
            try await field.account.session.online()
            field.found.loadMore()
            try await eventually { field.found.paging == .idle && field.found.asking == nil }
            #expect(field.found.hits.map(\.id) == shown)
            field.found.loadMore()
            try await eventually { field.found.hits.count > shown.count }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theScopeAndTheFiltersCanBeLetGo() async throws {
        try await withSearch { field in
            await field.type("from:@member-00001 bread")
            try await field.answered()
            field.search.look(in: .conversation)
            field.search.clearFilters()
            #expect(field.search.text == SearchText(typing: "bread"))
            try await field.answered()
            field.search.look(in: .server)
            try await field.answered()
            let asked = try await field.asked()
            #expect(asked.first?.author == field.member(1) && asked.first?.channelId == nil)
            #expect(asked.dropFirst().last?.author == nil)
            #expect(asked.map(\.channelId).suffix(2) == [field.channels[0], nil])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func comingBackLooksAgainForTheSameWithoutEmptyingTheScreen() async throws {
        try await withProofServer { proof, session in
            let account = OpenAccount(session)
            let search = MessageSearch(
                of: account, channelId: proof.channelIds(server: .primary)[0], language: .english,
                pause: .zero)
            _ = try await proof.prepareSearch(server: .primary, channel: 0, count: 1)
            // Written before the search is there, as by somebody quick.
            search.write(SearchText(typing: "bread"))
            var visit = Task { try await search.follow() }
            try await eventually { search.found.hits.count == 1 }
            visit.cancel()
            try await visit.value
            #expect(search.found.content == .hits)

            _ = try await proof.prepareSearch(server: .primary, channel: 0, count: 2)
            visit = Task { try await search.follow() }
            try await eventually { search.found.hits.count == 2 }
            visit.cancel()
            try await visit.value
        }
    }
}
