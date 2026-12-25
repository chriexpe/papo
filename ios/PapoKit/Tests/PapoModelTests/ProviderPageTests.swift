import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ProviderPageTests {
    /// Asks the page of the loopback server's video.
    private func withPage(_ body: @MainActor (ProviderPage, _ player: URL) throws -> Void)
        async throws
    {
        try await withCard(.video) { _, row in
            guard case .video(let poster) = row.previews.first?.card?.media,
                let player = poster.player
            else { throw NeverHappened(line: #line) }
            try body(ProviderPage(player), #require(URL(string: player.address())))
        }
    }

    private let elsewhere = URL(string: "https://elsewhere.example/watch")!

    @Test(.timeLimit(.minutes(1)))
    func thePageStaysThePlayer() async throws {
        try await withPage { page, player in
            #expect(page.answer(to: player, in: .page, isWanted: false) == .load)
            #expect(page.answer(to: elsewhere, in: .page, isWanted: false) == .fail)
            #expect(page.answer(to: nil, in: .page, isWanted: false) == .fail)
            var arrived = page
            arrived.hasArrived = true
            #expect(arrived.answer(to: elsewhere, in: .page, isWanted: false) == .refuse)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aLinkOpensOutsideOnlyWhenThePersonTapsIt() async throws {
        try await withPage { page, _ in
            #expect(
                page.answer(to: elsewhere, in: .page, isWanted: true) == .openOutside(elsewhere))
            #expect(
                page.answer(to: elsewhere, in: .window, isWanted: true)
                    == .openOutside(elsewhere))
            #expect(page.answer(to: elsewhere, in: .window, isWanted: false) == .refuse)
            let app = URL(string: "anotherapp://video/1")
            var arrived = page
            arrived.hasArrived = true
            #expect(arrived.answer(to: app, in: .page, isWanted: true) == .refuse)
            #expect(arrived.answer(to: app, in: .window, isWanted: true) == .refuse)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func framesLoadOverHTTPSOrEmpty() async throws {
        try await withPage { page, _ in
            #expect(page.answer(to: elsewhere, in: .frame, isWanted: false) == .load)
            for address in ["about:blank", "about:srcdoc"] {
                let empty = URL(string: address)
                #expect(page.answer(to: empty, in: .frame, isWanted: false) == .load)
            }
            let plain = URL(string: "http://elsewhere.example/frame")
            #expect(page.answer(to: plain, in: .frame, isWanted: false) == .refuse)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nothingIsSavedFromThePage() async throws {
        try await withPage { page, player in
            #expect(
                page.answer(to: player, in: .page, isWanted: true, isDownload: true) == .fail)
            #expect(
                page.answer(to: elsewhere, in: .frame, isWanted: true, isDownload: true)
                    == .refuse)
            #expect(
                page.answer(toResponseFrom: player, in: .page, status: 200, isFile: true) == .fail)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anErrorInPlaceOfThePlayerFailsIt() async throws {
        try await withPage { page, player in
            #expect(
                page.answer(toResponseFrom: player, in: .page, status: 200, isFile: false) == .load)
            #expect(
                page.answer(toResponseFrom: player, in: .page, status: 404, isFile: false) == .fail)
            #expect(
                page.answer(toResponseFrom: elsewhere, in: .page, status: 200, isFile: false)
                    == .fail)
            // The rest of the page can still play.
            #expect(
                page.answer(toResponseFrom: elsewhere, in: .frame, status: 404, isFile: false)
                    == .refuse)
        }
    }
}
