//! What a panel to pick GIFs from shows: the account's favorites, the ones it sent last, what is
//! trending at GIPHY, or what a search there finds. Nothing is asked of GIPHY before one of the last
//! two shows.

import Foundation
public import Observation
import PapoFFI

/// Lives as long as its panel is open.
@MainActor
@Observable
public final class GifShelf {
    public enum List: Hashable, Sendable {
        case favorites
        case recent
        case trending
    }

    public enum Content: Equatable, Sendable {
        case gifs
        /// The first ones are on their way.
        case loading
        /// The list has none, or none yet.
        case empty(List)
        case noneFound(search: String)
        /// GIPHY could not be reached.
        case failed
    }

    /// Those there are to choose from.
    public let lists: [List]
    /// The one that shows unless something is searched for.
    public private(set) var list: List
    /// What the search field holds. White space alone searches for nothing.
    public var query = "" {
        didSet { if query != oldValue { lookSoon() } }
    }

    /// As they were when the panel opened: a star moves nothing under the finger.
    @ObservationIgnored private let favorites: [LibraryGif]
    @ObservationIgnored private let recent: [LibraryGif]
    /// Kept while another list shows.
    @ObservationIgnored private let trending: GiphyPages
    /// Stays while the next search is being typed.
    private var search: GiphyPages?

    @ObservationIgnored private let ask: GiphyPages.Ask
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var looking: Task<Void, Never>?

    private static let mostRecent = 8
    /// GIPHY takes no longer search, counted in Unicode scalars.
    private static let longestSearch = 50
    /// The next page is asked for when so many are left to see.
    private static let ahead = 10

    /// `reachesGiphy` is false for a build that has no key for it.
    public convenience init(of account: OpenAccount, reachesGiphy: Bool) {
        let session = account.session
        self.init(
            of: account.favoriteGifs, reachesGiphy: reachesGiphy, pause: .milliseconds(300)
        ) { search, offset in
            if let search { return try await session.searchGifs(query: search, offset: offset) }
            return try await session.trendingGifs(offset: offset)
        }
    }

    /// Searches `pause` after the last change of the text.
    init(
        of library: FavoriteGifs, reachesGiphy: Bool, pause: Duration,
        ask: @escaping GiphyPages.Ask
    ) {
        favorites = library.all
        recent = Array(library.recent.prefix(Self.mostRecent))
        lists = reachesGiphy ? [.favorites, .recent, .trending] : [.favorites, .recent]
        // Without any favorite, that list says how to get one.
        list = favorites.isEmpty && reachesGiphy ? .trending : .favorites
        trending = GiphyPages(of: nil, ask: ask)
        self.ask = ask
        self.pause = pause
    }

    public var canSearch: Bool { lists.contains(.trending) }

    /// Whether the search has the place of the lists.
    public var isSearching: Bool { search != nil }

    /// The first list needs it as well: until then nothing is asked for.
    public func show(_ list: List) {
        self.list = list
        if list == .trending, trending.gifs.isEmpty { trending.loadMore() }
    }

    // MARK: What shows

    /// Nil while nothing of GIPHY's shows.
    private var pages: GiphyPages? { search ?? (list == .trending ? trending : nil) }

    public var gifs: [LibraryGif] {
        pages?.gifs ?? (list == .favorites ? favorites : recent)
    }

    public var content: Content {
        guard gifs.isEmpty else { return .gifs }
        guard let pages else { return .empty(list) }
        return switch pages.paging {
        case .loading: .loading
        case .failed: .failed
        case .idle: pages.search.map { .noneFound(search: $0) } ?? .empty(.trending)
        }
    }

    /// What becomes of the page after the GIFs that show.
    public var paging: GiphyPages.Paging { pages?.paging ?? .idle }

    /// The GIF at this place came on the screen.
    public func reached(_ place: Int) {
        guard let pages, pages.paging == .idle, place >= pages.gifs.count - Self.ahead else {
            return
        }
        pages.loadMore()
    }

    /// Asks once more, after GIPHY could not be reached.
    public func retry() { pages?.loadMore() }

    // MARK: Searching

    private func lookSoon() {
        looking?.cancel()
        guard let sought else {
            search = nil
            return
        }
        guard sought != search?.search else { return }
        looking = Task {
            guard (try? await Task.sleep(for: pause)) != nil else { return }
            let pages = GiphyPages(of: sought, ask: ask)
            search = pages
            pages.loadMore()
        }
    }

    private var sought: String? {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        return String(String.UnicodeScalarView(words.unicodeScalars.prefix(Self.longestSearch)))
    }
}
