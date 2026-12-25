import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct FavoriteGifsTests {
    /// Lends the library of the session's account while it is followed.
    private func withFavorites(
        of session: FfiSession, body: @MainActor (FavoriteGifs) async throws -> Void
    ) async throws {
        let favorites = FavoriteGifs(session)
        let following = Task { try await favorites.follow() }
        try await body(favorites)
        following.cancel()
        try await following.value
    }

    @Test(.timeLimit(.minutes(1)))
    func anUploadedGifIsKeptAsACopyThatOutlivesTheMessagesFile() async throws {
        try await withPictures([.gif("wave.gif"), .test("beach.png")]) { proof, session, row in
            let message = try #require(row.message)
            #expect(message.keepableGif(in: .file(row.attachments[1])) == nil)
            let gif = try #require(message.keepableGif(in: .file(row.attachments[0])))
            try await withFavorites(of: session) { favorites in
                // Nothing is said before it is known.
                #expect(favorites.contains(gif) == nil)
                await favorites.lookUp(gif)
                #expect(favorites.contains(gif) == false)

                try await favorites.set(gif, isFavorite: true)
                #expect(favorites.contains(gif) == true)
                try await eventually { favorites.all.count == 1 }
                guard case .own(let copy) = favorites.all[0] else {
                    throw NeverHappened(line: #line)
                }
                #expect(copy.title == "wave.gif")

                guard case .file(let source, _) = gif else { throw NeverHappened(line: #line) }
                try await proof.denyOwnedGifSource(server: .primary, source: source)
                #expect(try await session.pictureData(.ownedGif(id: copy.id)) == .gif(shade: 0))
            }
            // Another start of the app has to look it up.
            try await withFavorites(of: session) { favorites in
                await favorites.lookUp(gif)
                try await eventually { favorites.contains(gif) == true }
                try await favorites.set(gif, isFavorite: false)
                #expect(favorites.contains(gif) == false)
                try await eventually { favorites.all.isEmpty }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aGifFromGiphyIsKeptByItsIdAndOneFromElsewhereAsACopy() async throws {
        try await withCard(.giphyGif, pictures: [.gif("wave.gif")]) { session, row in
            // The GIF shows, and not its link.
            #expect(row.hidesText)
            guard case .picture(let picture) = row.previews[0].shown else {
                throw NeverHappened(line: #line)
            }
            let gif = try #require(row.message?.keepableGif(in: .page(picture)))
            guard case .library(.giphy(let known)) = gif else { throw NeverHappened(line: #line) }
            #expect(known.id == "proofgif0001" && known.title == "Harbour wave")
            try await withFavorites(of: session) { favorites in
                // The library was not read yet.
                #expect(favorites.contains(gif) == nil)
                try await eventually { favorites.contains(gif) == false }
                try await favorites.set(gif, isFavorite: true)
                #expect(favorites.contains(gif) == true)
                try await eventually { favorites.all.map(\.id) == [.giphy(known.id)] }
            }
        }
        try await withCard(.gif, pictures: [.gif("wave.gif")]) { session, row in
            guard case .picture(let picture) = row.previews[0].shown else {
                throw NeverHappened(line: #line)
            }
            let gif = try #require(row.message?.keepableGif(in: .page(picture)))
            guard case .file = gif else { throw NeverHappened(line: #line) }
            try await withFavorites(of: session) { favorites in
                try await favorites.set(gif, isFavorite: true)
                #expect(favorites.contains(gif) == true)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNewestFavoriteComesFirstWhateverItsKind() async throws {
        try await withPictures([.gif("one.gif", shade: 1), .gif("two.gif", shade: 2)]) {
            _, session, row in
            let message = try #require(row.message)
            let files = row.attachments.compactMap { message.keepableGif(in: .file($0)) }
            try await withFavorites(of: session) { favorites in
                try await favorites.set(files[0], isFavorite: true)
                try await favorites.set(.library(.giphy(.test("abc"))), isFavorite: true)
                try await favorites.set(files[1], isFavorite: true)
                try await eventually { favorites.all.count == 3 }
                #expect(favorites.all[1].id == .giphy("abc"))
                guard case .own(let newest) = favorites.all[0] else {
                    throw NeverHappened(line: #line)
                }
                #expect(newest.title == "two.gif")
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoChangesTheirMindOnTheWayGetsWhatTheyWantedLast() async throws {
        try await withPictures([.gif("wave.gif")]) { _, session, row in
            let gif = try #require(row.message?.keepableGif(in: .file(row.attachments[0])))
            try await withFavorites(of: session) { favorites in
                await favorites.lookUp(gif)
                let adding = Task { try await favorites.set(gif, isFavorite: true) }
                try await eventually { favorites.contains(gif) == true }
                // While that is on its way, or after it: the end is the same.
                try await favorites.set(gif, isFavorite: false)
                #expect(favorites.contains(gif) == false)
                try await adding.value
                try await eventually {
                    favorites.contains(gif) == false && favorites.all.isEmpty
                }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aGifThatCannotBeKeptSaysWhyAndIsNoFavorite() async throws {
        // One that is no GIF, whatever its name says, and one whose file is gone.
        let wrong = FfiProofPicture.test("wrong.gif", mimeType: "image/gif")
        try await withPictures([wrong, .gif("gone.gif")]) { proof, session, row in
            let message = try #require(row.message)
            let gifs = row.attachments.compactMap { message.keepableGif(in: .file($0)) }
            guard case .file(let source, _) = gifs[1] else { throw NeverHappened(line: #line) }
            try await proof.denyOwnedGifSource(server: .primary, source: source)
            try await withFavorites(of: session) { favorites in
                for (gif, failure) in zip(gifs, [.notKeepable, FavoriteGifs.Failure.notAdded]) {
                    await favorites.lookUp(gif)
                    await #expect(throws: failure) {
                        try await favorites.set(gif, isFavorite: true)
                    }
                    #expect(favorites.contains(gif) == false)
                }
                #expect(favorites.all.isEmpty)
            }
        }
    }
}
