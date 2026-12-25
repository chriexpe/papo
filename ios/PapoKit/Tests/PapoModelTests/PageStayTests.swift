import Observation
import Testing

@testable import PapoModel

@MainActor
@Suite struct PageStayTests {
    /// Goes on until it is ended.
    @MainActor
    private final class Work {
        private(set) var begun = 0
        private(set) var ended = 0

        func run() async {
            begun += 1
            try? await Task.sleep(for: .seconds(60))
            if Task.isCancelled { ended += 1 }
        }
    }

    /// What the person sees of the app.
    @MainActor
    @Observable
    final class Pages {
        /// Whether the page is still the last one.
        var isOpen = true
        /// How often somebody asked.
        @ObservationIgnored private(set) var looks = 0

        func look() -> Bool {
            looks += 1
            return isOpen
        }
    }

    private let work = Work()
    private let pages = Pages()

    /// The page is open, and something lies over the whole app.
    private func hidden() async throws -> PageStay {
        let stay = PageStay()
        stay.begin(work.run)
        try await eventually { work.begun == 1 }
        stay.hide(while: pages.look)
        // Once at once, and once to be told of changes.
        try await eventually { pages.looks >= 2 }
        return stay
    }

    @Test(.timeLimit(.minutes(1)))
    func whatLiesOverTheWholeAppEndsNothing() async throws {
        let stay = try await hidden()
        stay.begin(work.run)
        // And another time, which is also long enough for the first one to show.
        stay.hide(while: pages.look)
        try await eventually { pages.looks >= 4 }
        #expect(work.begun == 1 && work.ended == 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func workForSomethingElseTakesThePlaceOfWhatWentOn() async throws {
        let stay = try await hidden()
        stay.change(to: work.run)
        try await eventually { work.begun == 2 && work.ended == 1 }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPageThatIsLeftEndsAtOnceAndBeginsAgainWhenItIsBack() async throws {
        let stay = PageStay()
        stay.begin(work.run)
        try await eventually { work.begun == 1 }
        pages.isOpen = false
        stay.hide(while: pages.look)
        try await eventually { work.ended == 1 }

        stay.change(to: work.run)
        pages.isOpen = true
        stay.begin(work.run)
        try await eventually { work.begun == 2 }
        #expect(work.ended == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func aPageThatIsLeftUnderAVideoEndsThen() async throws {
        let stay = try await hidden()
        #expect(work.ended == 0)
        pages.isOpen = false
        try await eventually { work.ended == 1 }

        pages.isOpen = true
        stay.begin(work.run)
        try await eventually { work.begun == 2 }
    }

    @Test(.timeLimit(.minutes(1)))
    func nothingOutlivesThePage() async throws {
        var stay: PageStay? = try await hidden()
        #expect(stay != nil && work.ended == 0)
        stay = nil
        try await eventually { work.ended == 1 }
    }
}
