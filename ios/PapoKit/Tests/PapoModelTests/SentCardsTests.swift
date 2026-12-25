import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// That the loopback server's pages reach the app as a backend's would.
@MainActor
@Suite struct SentCardsTests {
    @Test(
        .timeLimit(.minutes(1)),
        arguments: [
            (FfiProofLinkCard.post, FfiCardKind.post), (.quotingPost, .post), (.clip, .post),
            (.communityPost, .communityPost), (.video, .video), (.track, .track),
            (.article, .article), (.page, .generic),
        ])
    func eachPageIsOfItsKindAndItsPicturesLoad(
        page: FfiProofLinkCard, kind: FfiCardKind
    ) async throws {
        try await withCard(page, pictures: [.test("a.png")]) { session, row in
            let card = try #require(row.message?.linkPreviews().first?.asCard)
            let view = card.snapshot()
            #expect(view.kind == kind && view.page != nil)
            let icon = try #require(view.details.siteIcon)
            #expect(try await session.pictureData(icon) == .face)
            let picture = try #require(view.picture)
            #expect(try await session.pictureData(picture.source) == .png)
            if let author = view.details.avatar {
                #expect(try await session.pictureData(author) == .face)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPostHasAllItsPicturesAndAClipItsVideo() async throws {
        let pictures = (1...5).map { FfiProofPicture.test("\($0).png") }
        try await withCard(.post, pictures: pictures) { session, row in
            let card = try #require(row.message?.linkPreviews().first?.asCard)
            #expect(card.snapshot().pictures.count == 5)
            let last = try #require(card.snapshot().pictures.last)
            #expect(try await session.pictureData(last.source) == .png)
        }
        try await withCard(.clip) { session, row in
            let card = try #require(row.message?.linkPreviews().first?.asCard)
            guard case .clip(let source, let size, _) = card.snapshot().video else {
                Issue.record("a video file was expected")
                return
            }
            #expect(size == .exact(widthPx: 320, heightPx: 180))
            let reader = MediaReader(source, of: session)
            #expect(try await reader.lengthBytes() > 0)
            await reader.close()
        }
    }
}

extension FfiLinkPreview {
    fileprivate var asCard: FfiLinkCard? {
        if case .card(let card) = self { card } else { nil }
    }
}
