import PapoFFI
import Testing

@testable import PapoModel

/// Stands for GIPHY, which no test reaches. It answers only when it is told to.
@MainActor
private final class StandInGiphy {
    struct Asked: Equatable {
        let search: String?
        let offset: UInt32
    }

    private(set) var asked: [Asked] = []
    private var waiting: [CheckedContinuation<FfiCatalogPage, any Error>] = []

    func ask(_ search: String?, _ offset: UInt32) async throws -> FfiCatalogPage {
        asked.append(Asked(search: search, offset: offset))
        return try await withCheckedThrowingContinuation { waiting.append($0) }
    }

    /// Answers what was asked first of all that waits.
    func answer(_ ids: [String], next: UInt32? = nil) async throws {
        try await eventually { !waiting.isEmpty }
        waiting.removeFirst().resume(
            returning: FfiCatalogPage(
                generation: 1, gifs: ids.map { .test($0) }, nextOffset: next))
    }

    func fail() async throws {
        try await eventually { !waiting.isEmpty }
        waiting.removeFirst().resume(throwing: FfiExpressionError.RateLimited)
    }
}

@MainActor
@Suite struct GifShelfTests {
    private func withFavorites(
        _ ids: [String] = [], body: @MainActor (FavoriteGifs) async throws -> Void
    ) async throws {
        try await withProofServer { _, session in
            let favorites = FavoriteGifs(session)
            let following = Task { try await favorites.follow() }
            for id in ids {
                try await favorites.set(.library(.giphy(.test(id))), isFavorite: true)
            }
            try await eventually { favorites.all.count == ids.count }
            try await body(favorites)
            following.cancel()
            try await following.value
        }
    }

    private func shelf(
        of favorites: FavoriteGifs, at giphy: StandInGiphy, pause: Duration = .zero
    ) -> GifShelf {
        let shelf = GifShelf(of: favorites, reachesGiphy: true, pause: pause, ask: giphy.ask)
        shelf.show(shelf.list)
        return shelf
    }

    private func ids(_ shelf: GifShelf) -> [LibraryGif.ID] { shelf.gifs.map(\.id) }

    @Test(.timeLimit(.minutes(1)))
    func itOpensOnTheFavoritesAndAsksGiphyForNothing() async throws {
        try await withFavorites(["one", "two"]) { favorites in
            let giphy = StandInGiphy()
            let shelf = shelf(of: favorites, at: giphy)
            #expect(shelf.lists == [.favorites, .recent, .trending] && shelf.canSearch)
            #expect(shelf.list == .favorites && shelf.content == .gifs)
            #expect(ids(shelf) == [.giphy("two"), .giphy("one")])
            // A star moves nothing until the panel opens again.
            try await favorites.set(.library(shelf.gifs[0]), isFavorite: false)
            try await eventually { favorites.all.count == 1 }
            #expect(shelf.gifs.count == 2)

            shelf.show(.recent)
            #expect(shelf.content == .empty(.recent) && giphy.asked.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutFavoritesItOpensOnWhatIsTrendingAndGoesOnAtTheEnd() async throws {
        try await withFavorites { favorites in
            let giphy = StandInGiphy()
            let shelf = shelf(of: favorites, at: giphy)
            #expect(shelf.list == .trending && shelf.content == .loading)
            let first = (0..<30).map { "a\($0)" }
            try await giphy.answer(first, next: 30)
            try await eventually { shelf.content == .gifs }
            shelf.reached(5)
            #expect(shelf.paging == .idle)
            shelf.reached(25)
            shelf.reached(26)
            #expect(shelf.paging == .loading && shelf.content == .gifs)
            // The order is GIPHY's, also where it repeats one.
            try await giphy.answer(["a0", "b"])
            try await eventually { shelf.paging == .idle }
            #expect(ids(shelf).suffix(3) == [.giphy("a29"), .giphy("a0"), .giphy("b")])
            shelf.reached(31)
            #expect(shelf.paging == .idle)
            #expect(giphy.asked.map(\.offset) == [0, 30])

            // Another list and back asks for nothing again.
            shelf.show(.favorites)
            #expect(shelf.content == .empty(.favorites))
            shelf.show(.trending)
            #expect(shelf.gifs.count == 32 && giphy.asked.count == 2)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyWhatIsStillThereAfterAPauseIsSearchedFor() async throws {
        try await withFavorites(["one"]) { favorites in
            let giphy = StandInGiphy()
            let shelf = shelf(of: favorites, at: giphy)
            for typed in ["c", "ca", " cat "] { shelf.query = typed }
            try await giphy.answer(["cat"])
            try await eventually { ids(shelf) == [.giphy("cat")] }
            #expect(giphy.asked == [.init(search: "cat", offset: 0)] && shelf.isSearching)

            // What was found stays while the next search is typed, and is gone with the last letter.
            shelf.query = "cat"
            #expect(shelf.isSearching)
            shelf.query = ""
            #expect(!shelf.isSearching && ids(shelf) == [.giphy("one")])

            shelf.query = String(repeating: "x", count: 60)
            try await giphy.answer([])
            let longest = String(repeating: "x", count: 50)
            try await eventually { shelf.content == .noneFound(search: longest) }
            #expect(giphy.asked.last?.search == longest)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAnswerToAnEarlierSearchIsNotShown() async throws {
        try await withFavorites { favorites in
            let giphy = StandInGiphy()
            let shelf = shelf(of: favorites, at: giphy)
            try await giphy.answer(["trend"])
            shelf.query = "cat"
            try await eventually { giphy.asked.count == 2 }
            shelf.query = "dog"
            try await eventually { giphy.asked.count == 3 }
            try await giphy.answer(["cat"])
            #expect(shelf.content == .loading)
            try await giphy.answer(["dog"])
            try await eventually { ids(shelf) == [.giphy("dog")] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func afterAFailureTheSameIsAskedForAgain() async throws {
        try await withFavorites { favorites in
            let giphy = StandInGiphy()
            let shelf = shelf(of: favorites, at: giphy)
            try await giphy.fail()
            try await eventually { shelf.content == .failed }
            shelf.retry()
            #expect(shelf.content == .loading)
            try await giphy.answer(["a"], next: 1)
            try await eventually { shelf.content == .gifs }
            // The next page alone can fail as well, and does not come by itself then.
            shelf.reached(0)
            try await giphy.fail()
            try await eventually { shelf.paging == .failed }
            shelf.reached(0)
            #expect(shelf.paging == .failed && shelf.content == .gifs)
            shelf.retry()
            try await giphy.answer(["b"])
            try await eventually { ids(shelf) == [.giphy("a"), .giphy("b")] }
            #expect(giphy.asked.map(\.offset) == [0, 0, 1, 1])
        }
    }

    /// The loopback server's SDK has no key, as a build has that nobody gave one.
    @Test(.timeLimit(.minutes(1)))
    func aBuildWithoutAKeyHasOnlyWhatIsTheAccountsOwn() async throws {
        try await withProofServer { _, session in
            let shelf = GifShelf(of: OpenAccount(session), reachesGiphy: false)
            #expect(shelf.lists == [.favorites, .recent] && !shelf.canSearch)
            #expect(shelf.list == .favorites && shelf.content == .empty(.favorites))
            await #expect(throws: FfiExpressionError.self) {
                try await session.trendingGifs(offset: 0)
            }
        }
    }

    @Test func eachGifGoesToTheShortestColumnAndLaterOnesMoveNone() {
        let gifs = [(200, 200), (200, 400), (200, 100), (200, 200), (0, 0)].enumerated()
            .map {
                LibraryGif.giphy(.test("\($0.offset)", width: $0.element.0, height: $0.element.1))
            }
        let columns = GifColumns(gifs).columns
        #expect(columns.map { $0.map(\.id) } == [[0, 2, 3], [1, 4]])
        #expect(columns[0].map(\.height) == [1, 0.5, 1] && columns[1].map(\.height) == [2, 1])
        let fewer = GifColumns(Array(gifs.prefix(3))).columns
        #expect(fewer == [Array(columns[0].prefix(2)), Array(columns[1].prefix(1))])
    }

    @Test func aGifOfOddShapeStillHasATile() {
        let gifs = [(10, 1000), (1000, 10)].map {
            LibraryGif.giphy(.test("a", width: $0.0, height: $0.1))
        }
        #expect(GifColumns(gifs).columns.map { $0[0].height } == [2, 0.3])
    }
}
