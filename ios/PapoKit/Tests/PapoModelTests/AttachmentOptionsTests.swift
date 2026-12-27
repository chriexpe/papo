import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct AttachmentOptionsTests {
    /// What the SDK draws, without its randomness.
    private let drawn = "k3v9x2m7q1w8r5t.jpg"

    private func options(_ name: String) -> AttachmentOptions { AttachmentOptions(name: name) }

    @Test func onlyWhatComesBeforeTheEndingIsTyped() {
        var film = options("Night shift.final.MOV")
        #expect(film.stem == "Night shift.final" && film.ending == ".MOV")
        film.stem = "Bread"
        #expect(film.name == "Bread.MOV")
        #expect(options("Makefile").stem == "Makefile")
        #expect(options("Makefile").name == "Makefile")
        #expect(options(".profile").name == ".profile")
    }

    @Test func aFileHasToBeCalledSomething() {
        var file = options("a.txt")
        #expect(file.hasName)
        file.stem = "  "
        #expect(!file.hasName)
    }

    @Test func aNameIsSentWithoutWhatTheSDKRefuses() {
        var file = options("a.txt")
        file.stem = " Rua/\\1 \n"
        #expect(file.forSending.name == "Rua__1 _.txt")
    }

    @Test func aDrawnNameTakesThePlaceOfTheWholeName() {
        var photo = options("IMG_0042.JPG")
        photo.drawName { name in
            #expect(name == "IMG_0042.JPG")
            return drawn
        }
        #expect(photo.name == drawn)
        #expect(!photo.removesMetadata)
    }

    @Test func theNameGoesWithTheMetadataAndComesBackWithIt() {
        var photo = options("IMG_0042.JPG")
        photo.stem = "Bread"
        photo.removeMetadata(true) { _ in drawn }
        #expect(photo.name == drawn && photo.removesMetadata)
        // Another one can still be drawn.
        photo.drawName { _ in "aaaaaaaaaaaaaaa.jpg" }
        photo.removeMetadata(false)
        #expect(photo.name == "Bread.JPG" && !photo.removesMetadata)
    }

    @Test func aNameThatCannotBeDrawnStays() {
        struct NoRandomness: Error {}
        var photo = options("IMG_0042.JPG")
        photo.drawName { _ in throw NoRandomness() }
        #expect(photo.name == "IMG_0042.JPG")
    }
}

/// The options on their way through the SDK to the server.
@MainActor
@Suite struct ChosenAttachmentOptionsTests {
    @Test(.timeLimit(.minutes(1)))
    func theNameAndTheSpoilerReachTheServer() async throws {
        try await withComposer { _, session, composer in
            _ = try await composer.attached("first.png", .png)
            let photo = try await composer.attached("IMG_0042.png", .png)
            var options = photo.options
            options.stem = "Bread"
            options.isSpoiler = true
            composer.apply(options, to: photo)
            #expect(composer.fileNames == ["first.png", "Bread.png"])

            let files = try await composer.sentFiles(in: session)
            #expect(files.map(\.originalFileName) == ["first.png", "Bread.png"])
            #expect(files.map(\.spoiler) == [false, true])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSpoilerIsOneBeforeTheServerHasIt() async throws {
        try await withComposer { proof, session, composer in
            try await session.withTimeline(channelId: composer.channelId) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                let hold = try await proof.holdSend(server: .primary, channel: 0)
                _ = try await composer.attached("first.png", .png)
                let photo = try await composer.attached("second.png", .png)
                var options = photo.options
                options.isSpoiler = true
                composer.apply(options, to: photo)
                composer.send()
                try await hold.started()
                try await eventually {
                    let row = state.image?.rows.last { $0.message?.sendState != nil }?.message
                    return row?.unsentAttachments.map(\.isSpoiler) == [false, true]
                }
                hold.release()
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutItsMetadataAPictureGoesUnderTheNameThatWasShown() async throws {
        try await withComposer { _, session, composer in
            let photo = try await composer.attached("IMG_0042.png", .commentedPng)
            #expect(await composer.canRemoveMetadata(from: photo))
            var options = photo.options
            options.removeMetadata(true)
            composer.apply(options, to: photo)
            let shown = photo.name
            #expect(shown != "IMG_0042.png" && shown.hasSuffix(".png"))

            let files = try await composer.sentFiles(in: session)
            #expect(files.map(\.originalFileName) == [shown])
            #expect(files.map(\.sizeBytes) == [Int64(Data.png.count)])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aStoredDraftKeepsTheOptionsAndTheyCanBeChangedAgain() async throws {
        try await withComposer { proof, session, writer in
            let photo = try await writer.attached("IMG_0042.png", .commentedPng)
            var options = photo.options
            options.isSpoiler = true
            options.removeMetadata(true)
            writer.apply(options, to: photo)
            await writer.saveNow()

            let composer = try proof.composer(session)
            await composer.load()
            let restored = try #require(composer.draft.attachments.first)
            #expect(restored.name == photo.name)
            #expect(restored.options.isSpoiler && restored.options.removesMetadata)

            var changed = restored.options
            changed.isSpoiler = false
            changed.removeMetadata(false)
            changed.stem = "Bread"
            composer.apply(changed, to: restored)
            let files = try await composer.sentFiles(in: session)
            #expect(files.map(\.originalFileName) == ["Bread.png"])
            #expect(files.map(\.spoiler) == [false])
            #expect(files.map(\.sizeBytes) == [Int64(Data.commentedPng.count)])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatTheSDKCannotCleanOffersNoRemoval() async throws {
        try await withComposer { _, _, composer in
            let text = try await composer.attached("notes.txt", Data("flour".utf8))
            #expect(await !composer.canRemoveMetadata(from: text))
            let photo = try await composer.attached("photo.heic", .heicHead)
            #expect(await !composer.canRemoveMetadata(from: photo))
        }
    }

    /// Its head is whole, so nothing speaks against it before the SDK has to turn it upright.
    @Test(.timeLimit(.minutes(1)))
    func aPictureThatCannotBeCleanedAfterAllComesBackAndSaysWhy() async throws {
        try await withComposer { _, session, composer in
            let photo = try await composer.attached("photo.png", .brokenSidewaysPng)
            #expect(await composer.canRemoveMetadata(from: photo))
            var options = photo.options
            options.removeMetadata(true)
            composer.apply(options, to: photo)
            composer.send()
            try await eventually { composer.problem != nil }
            #expect(composer.problem == .metadataStays)
            #expect(composer.draft.attachments.map(\.id) == [photo.id])

            // As it is, it goes.
            options.removeMetadata(false)
            composer.apply(options, to: photo)
            #expect(composer.problem == nil)
            let files = try await composer.sentFiles(in: session)
            #expect(files.map(\.originalFileName) == ["photo.png"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureGoesTurnedAndCutAlsoFromAStoredDraft() async throws {
        try await withComposer { proof, session, writer in
            let photo = try await writer.attached("photo.png", .grey(width: 40, height: 20))
            guard case .picture(let width, let height) = await writer.cutting(of: photo) else {
                throw NeverHappened(line: #line)
            }
            var crop = PictureCrop(width: width, height: height, cut: nil)
            crop.turn()
            crop.take(.wide)
            var options = photo.options
            options.pictureCut = crop.cut
            writer.apply(options, to: photo)
            await writer.saveNow()

            let composer = try proof.composer(session)
            await composer.load()
            let restored = try #require(composer.draft.attachments.first)
            #expect(restored.options.pictureCut == crop.cut)
            let sent = try #require(await composer.sentFiles(in: session).first)
            // All of the width that the turned picture has.
            let id = try #require(sent.id)
            let bytes = try await session.pictureData(.attachment(id: id))
            #expect(bytes.pngSize == [20, 11])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureThatCannotBeCutComesBackAndSaysWhy() async throws {
        try await withComposer { _, _, composer in
            let photo = try await composer.attached("photo.png", .brokenSidewaysPng)
            var options = photo.options
            options.pictureCut = PictureCut(quarterTurns: 1, area: nil)
            composer.apply(options, to: photo)
            composer.send()
            try await eventually { composer.problem != nil }
            #expect(composer.problem == .cutFailed)
            #expect(composer.draft.attachments.map(\.id) == [photo.id])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyAPictureThatStandsStillCanBeCut() async throws {
        try await withComposer { _, _, composer in
            let text = try await composer.attached("notes.txt", Data("flour".utf8))
            #expect(await composer.cutting(of: text) == nil)
            let foreign = try await composer.attached("photo.heic", .heicHead)
            #expect(await composer.cutting(of: foreign) == nil)
            let moving = try await composer.attached("wave.gif", .movingGif)
            #expect(await composer.cutting(of: moving) == nil)
            #expect(await composer.canRemoveMetadata(from: moving), "the SDK can read it")
            // Whatever it is called.
            let named = try await composer.attached("photo.txt", .png)
            #expect(await composer.cutting(of: named) != nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileThatWasTakenOutIsNotChangedAnyMore() async throws {
        try await withComposer { _, _, composer in
            let photo = try await composer.attached("a.png", .png)
            composer.remove(photo)
            var options = photo.options
            options.stem = "b"
            composer.apply(options, to: photo)
            #expect(photo.name == "a.png")
        }
    }
}

extension Data {
    /// A pixel that a camera took on its side, with nothing in it that can be decoded.
    fileprivate static let brokenSidewaysPng = Data(
        base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAGmVYSWZNTQAqAAAACAABARIAAwAAAAEABgAAAAAAANZnS2kAAAAKSURBVG5vIHBpY3R1cmUe9FdlAAAAAElFTkSuQmCC"
    )!

    fileprivate static func grey(width: Int, height: Int) -> Data {
        png(width: width, height: height) { _, _ in .grey }
    }

    /// Two pictures of one pixel.
    fileprivate static let movingGif: Data = {
        let one = gif(shade: 0)
        let picture = one[19..<one.count - 1]
        return one[..<19] + picture + picture + [0x3B]
    }()

    /// Its width and height, as its head says them.
    fileprivate var pngSize: [UInt32] {
        [16, 20].map { start in
            self[start..<start + 4].reduce(0) { $0 << 8 | UInt32($1) }
        }
    }
}
