import Foundation
import PapoFFI
import Synchronization
import Testing

@testable import PapoModel

@MainActor
@Suite struct AttachmentTileTests {
    /// Attaches one file and gives it back, without waiting for it.
    private func attach(
        _ name: String, _ bytes: Data, behind gate: Gate? = nil, to composer: Composer
    ) throws -> DraftAttachment {
        composer.attach(name: name) {
            await gate?.pass()
            return PickedFile(name: name, bytes: bytes)
        }
        return try #require(composer.draft.attachments.last)
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureShowsOnceItIsThere() async throws {
        try await withComposer { _, _, composer in
            let gate = Gate()
            let picture = try attach("photo.png", .png, behind: gate, to: composer)
            #expect(await composer.pictureData(of: picture) == nil)
            await gate.open()
            try await eventually { composer.hasItsFiles }
            #expect(await composer.pictureData(of: picture) == .png)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRestoredPictureShowsToo() async throws {
        try await withComposer { proof, session, writer in
            _ = try attach("photo.png", .png, to: writer)
            try await eventually { writer.hasItsFiles }
            await writer.saveNow()

            let composer = try proof.composer(session)
            await composer.load()
            let restored = try #require(composer.draft.attachments.first)
            #expect(await composer.pictureData(of: restored) == .png)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilmIsKnownByItsNameAndHasNoPicture() async throws {
        try await withComposer { _, _, composer in
            let film = try attach("film.mov", Data("a film".utf8), to: composer)
            #expect(film.kindByName == .video)
            try await eventually { composer.hasItsFiles }
            #expect(await composer.pictureData(of: film) == nil)
        }
    }

    /// Its first picture can lie anywhere in the file, and more than one piece away.
    @Test(.timeLimit(.minutes(1)))
    func aFilmIsReadFromAnyPlace() async throws {
        try await withComposer { _, _, composer in
            let bytes = Data((0..<700_000).map { UInt8(truncatingIfNeeded: $0 / 251) })
            let film = try attach("film.mov", bytes, to: composer)
            try await eventually { composer.hasItsFiles }
            let reader = try #require(composer.film(of: film))
            #expect(try await reader.lengthBytes() == 700_000)
            let end = Mutex(Data())
            try await reader.read(from: 500_000) { piece in end.withLock { $0 += piece } }
            #expect(end.withLock(\.self) == bytes[500_000...])
            await reader.close()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSoundBecomesAFileThatSaysWhatItIsUntilRemoved() async throws {
        try await withComposer { _, _, composer in
            let bytes = Data((0..<700_000).map { UInt8(truncatingIfNeeded: $0 / 251) })
            let sound = try attach("voice.ogg", bytes, to: composer)
            #expect(await composer.soundFile(of: sound, in: .temporaryDirectory) == nil)
            try await eventually { composer.hasItsFiles }
            #expect(composer.film(of: sound) == nil)
            let copy = try #require(
                await composer.soundFile(of: sound, in: .temporaryDirectory))
            #expect(copy.url.pathExtension == "ogg")
            #expect(try Data(contentsOf: copy.url) == bytes)
            copy.remove()
            #expect(!FileManager.default.fileExists(atPath: copy.url.path()))
        }
    }

    /// Other apps could not show it as a picture either.
    @Test(.timeLimit(.minutes(1)))
    func aPictureInAnotherFormatIsAFile() async throws {
        try await withComposer { _, _, composer in
            let file = try attach("photo.heic", Data("another format".utf8), to: composer)
            try await eventually { composer.hasItsFiles }
            #expect(file.kindByName == .file)
            #expect(await composer.pictureData(of: file) == nil)
        }
    }
}
