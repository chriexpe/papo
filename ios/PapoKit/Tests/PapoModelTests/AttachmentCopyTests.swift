import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct AttachmentCopyTests {
    /// Lends a file with these bytes in a folder of its own.
    private func withFile(_ bytes: Data, _ body: @MainActor (URL) async throws -> Void) async throws
    {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "picked")
        try bytes.write(to: file)
        try await body(file)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileArrivesWholeAndLeavesItsFolder() async throws {
        try await withProofServer { _, session in
            // More than one write takes, and more than one read gives. Put together from pieces:
            // byte by byte would hold up the main thread, which all tests share.
            var bytes = Data()
            for number in UInt8.min...200 { bytes.append(Data(repeating: number, count: 3001)) }
            try await withFile(bytes) { url in
                let picked = try PickedFile(name: "film.mov", takingOver: url)
                #expect(!FileManager.default.fileExists(atPath: url.path()))
                let staged = try await session.beginAttachmentInput().copy(picked.bytes)
                #expect(try staged.sizeBytes() == 201 * 3001)
                #expect(try await session.pictureData(staged) == bytes)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEmptyFileArrivesToo() async throws {
        try await withProofServer { _, session in
            try await withFile(Data()) { url in
                let picked = try PickedFile(name: "nothing.txt", takingOver: url)
                let staged = try await session.beginAttachmentInput().copy(picked.bytes)
                #expect(try await session.pictureData(staged).isEmpty)
            }
        }
    }

    @Test func aFileThatIsOnlyLentStaysWhereItIs() async throws {
        try await withFile(Data("lent".utf8)) { url in
            let picked = try PickedFile(copying: url)
            #expect(picked.name == "picked")
            #expect(FileManager.default.fileExists(atPath: url.path()))
            // The lender may do what it wants with it afterwards.
            try FileManager.default.removeItem(at: url)
            #expect(picked.bytes == Data("lent".utf8))
        }
    }

    @Test func aFileThatIsGoneIsNotTakenOver() {
        #expect(throws: (any Error).self) {
            try PickedFile(name: "gone", takingOver: URL(filePath: "/nowhere/gone"))
        }
    }

    /// The SDK copies two files at a time, and lets two pieces of each other file wait.
    @Test(.timeLimit(.minutes(1)))
    func aCopyThatWaitsForItsTurnCanBeCancelled() async throws {
        try await withProofServer { _, session in
            let stalled = try (0..<2).map { _ in try session.beginAttachmentInput() }
            for input in stalled {
                // The third piece fits only once the first is being copied.
                for _ in 0..<3 { try await input.write(bytes: Data(count: 1)) }
            }
            let waiting = Task {
                try await session.beginAttachmentInput().copy(Data("has every byte".utf8))
            }
            try await Task.sleep(for: .milliseconds(100))
            waiting.cancel()
            await #expect(throws: (any Error).self) { try await waiting.value }

            for input in stalled { input.cancel() }
            let staged = try await session.beginAttachmentInput().copy(Data("next".utf8))
            #expect(try staged.sizeBytes() == 4)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileIsShownAsTheMessageWillShowIt() async throws {
        try await withProofServer { _, session in
            func kind(_ bytes: Data, _ name: String) async throws -> FfiAttachmentKind {
                let staged = try await session.beginAttachmentInput().copy(bytes)
                return await session.kind(of: staged, named: name)
            }
            let pictures = [
                try await kind(.png, "photo.png"), try await kind(.png, "no ending"),
            ]
            #expect(pictures == [.image, .image])
            let others = [
                try await kind(Data("no picture".utf8), "photo.png"),
                try await kind(Data("no film either".utf8), "IMG_0001.MOV"),
                try await kind(Data("words".utf8), "notes.txt"),
            ]
            #expect(others == [.file, .video, .file])
        }
    }
}
