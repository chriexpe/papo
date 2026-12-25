//! What GIPHY answers to one question, page by page, in GIPHY's order. Which question that is, and
//! when it is asked, is `GifShelf`'s to say.

public import Observation
import PapoFFI

@MainActor
@Observable
public final class GiphyPages {
    public enum Paging: Equatable, Sendable {
        case idle
        case loading
        /// GIPHY could not be reached, or did not answer.
        case failed
    }

    /// Asks GIPHY for the page at an offset. Without a search it is what is trending.
    typealias Ask = @MainActor (_ search: String?, _ offset: UInt32) async throws -> FfiCatalogPage

    public private(set) var gifs: [LibraryGif] = []
    public private(set) var paging = Paging.idle

    /// Nil for what is trending.
    let search: String?
    /// Where the next page begins. Nil after the last one.
    @ObservationIgnored private var next: UInt32? = 0
    @ObservationIgnored private let ask: Ask

    init(of search: String?, ask: @escaping Ask) {
        self.search = search
        self.ask = ask
    }

    /// Gets the first page or the next one, also after that failed. Does nothing when there is none.
    func loadMore() {
        guard paging != .loading, let offset = next else { return }
        paging = .loading
        // Ends by itself: the SDK gives up on GIPHY after a while, and nobody waits for a page of a
        // question that was left.
        Task {
            do {
                let page = try await ask(search, offset)
                gifs += page.gifs.map(LibraryGif.giphy)
                next = page.nextOffset
                paging = .idle
            } catch {
                paging = .failed
            }
        }
    }
}
