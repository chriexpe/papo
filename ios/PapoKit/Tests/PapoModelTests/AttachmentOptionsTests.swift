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
    /// Attaches one file and waits until the SDK has it.
    private func attach(
        _ name: String, _ bytes: Data, to composer: Composer
    ) async throws -> DraftAttachment {
        composer.attach(name: name) { PickedFile(name: name, bytes: bytes) }
        try await eventually { composer.hasItsFiles }
        return try #require(composer.draft.attachments.last)
    }

    /// The files of the message that `composer` sends now, as the server has them.
    private func sent(
        from composer: Composer, in session: FfiSession
    ) async throws -> [FfiAttachment] {
        var files: [FfiAttachment] = []
        try await session.withTimeline(channelId: composer.channelId) { timeline in
            let state = TimelineState()
            let following = Task { try await state.follow(timeline, of: session) }
            try await eventually { !state.messageIds.isEmpty }
            composer.send()
            try await eventually {
                let row = state.image?.rows.last { $0.message?.isOwn == true }?.message
                files = row?.attachments ?? []
                return !files.isEmpty
            }
            following.cancel()
            try await following.value
        }
        return files
    }

    @Test(.timeLimit(.minutes(1)))
    func theNameAndTheSpoilerReachTheServer() async throws {
        try await withComposer { _, session, composer in
            _ = try await attach("first.png", .png, to: composer)
            let photo = try await attach("IMG_0042.png", .png, to: composer)
            var options = photo.options
            options.stem = "Bread"
            options.isSpoiler = true
            composer.apply(options, to: photo)
            #expect(composer.fileNames == ["first.png", "Bread.png"])

            let files = try await sent(from: composer, in: session)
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
                _ = try await attach("first.png", .png, to: composer)
                let photo = try await attach("second.png", .png, to: composer)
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
            let photo = try await attach("IMG_0042.png", .commentedPng, to: composer)
            #expect(await composer.canRemoveMetadata(from: photo))
            var options = photo.options
            options.removeMetadata(true)
            composer.apply(options, to: photo)
            let shown = photo.name
            #expect(shown != "IMG_0042.png" && shown.hasSuffix(".png"))

            let files = try await sent(from: composer, in: session)
            #expect(files.map(\.originalFileName) == [shown])
            #expect(files.map(\.sizeBytes) == [Int64(Data.png.count)])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aStoredDraftKeepsTheOptionsAndTheyCanBeChangedAgain() async throws {
        try await withComposer { proof, session, writer in
            let photo = try await attach("IMG_0042.png", .commentedPng, to: writer)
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
            let files = try await sent(from: composer, in: session)
            #expect(files.map(\.originalFileName) == ["Bread.png"])
            #expect(files.map(\.spoiler) == [false])
            #expect(files.map(\.sizeBytes) == [Int64(Data.commentedPng.count)])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatTheSDKCannotCleanOffersNoRemoval() async throws {
        try await withComposer { _, _, composer in
            let text = try await attach("notes.txt", Data("flour".utf8), to: composer)
            #expect(await !composer.canRemoveMetadata(from: text))
            let photo = try await attach("photo.heic", .heicHead, to: composer)
            #expect(await !composer.canRemoveMetadata(from: photo))
        }
    }

    /// Its head is whole, so nothing speaks against it before the SDK has to turn it upright.
    @Test(.timeLimit(.minutes(1)))
    func aPictureThatCannotBeCleanedAfterAllComesBackAndSaysWhy() async throws {
        try await withComposer { _, session, composer in
            let photo = try await attach("photo.png", .brokenSidewaysPng, to: composer)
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
            let files = try await sent(from: composer, in: session)
            #expect(files.map(\.originalFileName) == ["photo.png"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileThatWasTakenOutIsNotChangedAnyMore() async throws {
        try await withComposer { _, _, composer in
            let photo = try await attach("a.png", .png, to: composer)
            composer.remove(photo)
            var options = photo.options
            options.stem = "b"
            composer.apply(options, to: photo)
            #expect(photo.name == "a.png")
        }
    }
}

extension Data {
    /// `png` with a comment in it.
    fileprivate static let commentedPng = Data(
        base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC3RFWHRDb21tZW50AFJ1YYNP5W0AAAANSURBVHjaY2T4z1APAAOGAYBaNH1rAAAAAElFTkSuQmCC"
    )!

    /// How a photo in the iPhone's own format begins.
    fileprivate static let heicHead =
        Data([0, 0, 0, 24]) + Data("ftypheic".utf8) + Data([0, 0, 0, 0]) + Data("mif1heic".utf8)

    /// A pixel that a camera took on its side, with nothing in it that can be decoded.
    fileprivate static let brokenSidewaysPng = Data(
        base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAGmVYSWZNTQAqAAAACAABARIAAwAAAAEABgAAAAAAANZnS2kAAAAKSURBVG5vIHBpY3R1cmUe9FdlAAAAAElFTkSuQmCC"
    )!
}
