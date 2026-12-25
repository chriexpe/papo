//! What a search found: asking the server, the pages of its answer, and trying again. What is asked
//! for, and when there is nothing to ask, is `MessageSearch`'s to say. `WholeMessages` finds what the
//! answer does not have.

import Foundation
public import Observation
public import PapoFFI

@MainActor
@Observable
public final class FoundMessages {
    public enum Content: Equatable, Sendable {
        /// Nothing was asked for yet.
        case nothing
        /// The first answer is on its way.
        case searching
        case hits
        case noMatches
        /// The server did not answer, or there is no connection.
        case failed
    }

    /// The messages after the ones that are there.
    public enum Paging: Equatable, Sendable {
        case idle
        case loading
        case failed
    }

    public private(set) var content = Content.nothing
    /// The newest first. Those of the last question stay until the next answer is there.
    public private(set) var hits: [SearchHit] = []
    /// Nil while there are no hits.
    public private(set) var count: FfiSearchCount?
    public private(set) var paging = Paging.idle

    /// Whether the answer to the last question is still to come.
    public var isAsking: Bool { content != .failed && asked != nil && asked != answered }
    /// Whether the hits answer an earlier question than that.
    public var isOutdated: Bool { content == .hits && isAsking }

    /// Two are the same when the same is looked for in the same place.
    struct Question: Equatable, Sendable {
        let raw: String
        let scope: FfiSearchScope
        let draft: FfiSearchDraft
        /// The one that `draft` was read on.
        let surface: FfiSearch

        nonisolated static func == (one: Self, other: Self) -> Bool {
            one.raw == other.raw && one.scope == other.scope
        }
    }

    /// The pages of one answer. The SDK takes the next one only from the surface and over the
    /// connection that the answer came by.
    private struct Pages {
        let surface: FfiSearch
        let results: FfiSearchResults
        let connection: UInt64
        var next: FfiSearchCursor?
    }

    /// What the server was asked last, or is about to be asked.
    private var asked: Question?
    /// What the hits are for.
    private var answered: Question?
    /// Nil when the hits are from a surface that is gone, or when something else was asked since: the
    /// SDK goes on only with the answer to its last question.
    @ObservationIgnored private var pages: Pages?
    /// Nil while no answer is awaited.
    @ObservationIgnored private(set) var asking: Task<Void, Never>?
    @ObservationIgnored private var isPausing = false
    @ObservationIgnored private var turning: Task<Void, Never>?
    @ObservationIgnored private let wholeMessages: WholeMessages
    /// Whether what is missing of the hits can only be found with another answer.
    @ObservationIgnored private var isCutOff = false
    /// Whether the server can be asked now. What failed without it is asked for again with it.
    @ObservationIgnored var isOnline = false {
        didSet { catchUp() }
    }

    private let session: FfiSession
    private let timeZone: FfiTimeZone

    /// The next page is asked for when so many of the hits are left to see.
    private static let ahead = 10

    init(session: FfiSession, timeZone: TimeZone) {
        self.session = session
        self.timeZone = FfiTimeZone(timeZone)
        wholeMessages = WholeMessages(session)
        wholeMessages.cutOff = { [weak self] in
            self?.isCutOff = true
            self?.catchUp()
        }
        wholeMessages.tell = { [weak self] id, message in
            guard let index = self?.hits.firstIndex(where: { $0.id == id }) else { return }
            self?.hits[index].settle(as: message)
        }
    }

    // MARK: Asking

    /// Asks after `pause`, unless something else is asked before. The same question is not asked
    /// twice.
    func ask(_ question: Question, after pause: Duration?) {
        guard question != asked || (isPausing && pause == nil) else { return }
        abandon()
        asked = question
        if content != .hits && content != .noMatches { content = .searching }
        isPausing = pause != nil
        asking = Task {
            if let pause {
                guard (try? await Task.sleep(for: pause)) != nil else { return }
                isPausing = false
            }
            await answer(question)
        }
    }

    /// Asks once more, as after there was no answer.
    public func retry() {
        guard let question = asked else { return }
        asked = nil
        ask(question, after: nil)
    }

    private func catchUp() {
        // What is on its way comes over the new connection.
        guard isOnline, asking == nil, content == .failed || isCutOff else { return }
        retry()
    }

    /// Nothing is asked for, and nothing is shown.
    func forget() {
        abandon()
        asked = nil
        answered = nil
        pages = nil
        letGoOfWholeMessages()
        hits = []
        count = nil
        content = .nothing
    }

    /// Finds nothing without asking the server, which could only say the same.
    func findNothing() {
        forget()
        content = .noMatches
    }

    /// Lets go of what is on its way. What was found stays.
    func abandon() {
        asking?.cancel()
        asking = nil
        isPausing = false
        turning?.cancel()
        turning = nil
        paging = .idle
        // Without their pages the hits have no end, so they are looked for once more.
        asked = pages == nil ? nil : answered
        // Nor is anything left of a failure to try again.
        if content == .searching || content == .failed { content = .nothing }
    }

    /// The surface is about to go. What was found stays, for as long as its page is out of sight.
    func leave() {
        pages = nil
        letGoOfWholeMessages()
        abandon()
    }

    private func letGoOfWholeMessages() {
        wholeMessages.stop()
        isCutOff = false
    }

    private func answer(_ question: Question) async {
        while !Task.isCancelled {
            let connection = session.generation()
            pages = nil
            do {
                let first = try await question.surface.search(
                    draft: question.draft, timeZone: timeZone)
                try Task.checkCancellation()
                var pages = Pages(
                    surface: question.surface, results: try first.results(),
                    connection: connection)
                var batches = [try await rows(of: pages.results.snapshot(), in: pages)]
                // The same question is asked again behind the person's back, who can be far down in
                // what it found. The new answer reaches as far as the last one.
                let reach = question == answered ? hits.count : 0
                var found = batches[0].items.count
                while found < reach, let next = batches.last?.next {
                    let batch = try await page(at: next, in: pages)
                    found += batch.items.count
                    batches.append(batch)
                }
                pages.next = batches.last?.next
                self.pages = pages
                answered = question
                let last = hits
                hits = []
                letGoOfWholeMessages()
                for batch in batches { add(batch, of: pages, after: last) }
                content = hits.isEmpty ? .noMatches : .hits
                asking = nil
                return
            } catch  where Task.isCancelled {
                return
            } catch  where session.generation() != connection {
                // The answer was lost with its connection. Each turn takes yet another one.
            } catch {
                forget()
                asked = question
                content = .failed
                return
            }
        }
    }

    /// `batch`, or the first one after it that has rows: the SDK leaves out what the server found on
    /// the wrong side of midnight.
    private func rows(of batch: FfiSearchBatch, in pages: Pages) async throws -> FfiSearchBatch {
        guard batch.items.isEmpty, let next = batch.next else { return batch }
        return try await page(at: next, in: pages)
    }

    private func page(at cursor: FfiSearchCursor, in pages: Pages) async throws -> FfiSearchBatch {
        let page = try await pages.surface.page(cursor: cursor)
        try Task.checkCancellation()
        return try await rows(of: pages.results.append(page: page), in: pages)
    }

    /// What was whole among the hits of the `last` answer stays so, or its files would go and come back.
    /// Not when it was edited since.
    private func add(_ batch: FfiSearchBatch, of pages: Pages, after last: [SearchHit] = []) {
        let whole = Dictionary(
            last.lazy.filter { $0.extent == .whole }.map { ($0.id, $0.message) },
            uniquingKeysWith: { first, _ in first })
        var new = batch.items.compactMap(SearchHit.init)
        for index in new.indices {
            guard let message = whole[new[index].id], new[index].says(theSameAs: message)
            else { continue }
            new[index].settle(as: message)
        }
        hits += new
        count = hits.isEmpty ? nil : batch.count
        wholeMessages.look(
            for: new.filter { $0.extent == .words }, on: pages.surface, over: pages.connection)
    }

    // MARK: Paging

    /// This hit came on the screen. It is `left` as often as it is reached.
    public func reached(_ hit: SearchHit) {
        wholeMessages.appeared(hit.id)
        guard paging == .idle, hits.suffix(Self.ahead).contains(where: { $0.id == hit.id })
        else { return }
        loadMore()
    }

    /// This hit went from the screen.
    public func left(_ hit: SearchHit) {
        wholeMessages.disappeared(hit.id)
    }

    /// Gets the next page, also after it failed. Not while other hits are about to come.
    public func loadMore() {
        guard asking == nil, paging != .loading, let pages, let next = pages.next else { return }
        paging = .loading
        turning = Task {
            do {
                let batch = try await page(at: next, in: pages)
                self.pages?.next = batch.next
                add(batch, of: pages)
                paging = .idle
            } catch  where Task.isCancelled {
                // Something else was asked for.
            } catch  where session.generation() != pages.connection {
                // It goes on only from an answer that came over the new connection.
                retry()
            } catch {
                paging = .failed
            }
        }
    }
}
