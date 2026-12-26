import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct AttachmentFileTests {
    /// Lends a folder that `attachmentFile` makes its own in.
    private func withFolder(_ body: @MainActor (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    private func isEmpty(_ folder: URL) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path()))?.isEmpty == true
    }

    @Test(.timeLimit(.minutes(1)))
    func anAttachmentBecomesAFileUnderItsOwnNameUntilRemoved() async throws {
        try await withProofServer { proof, session in
            guard
                case .attachment(let id) = try await proof.mediaSource(
                    server: .primary, sizeBytes: 300_000)
            else { throw NeverHappened(line: #line) }
            try await withFolder { folder in
                let file = try await session.attachmentFile(id: id, name: "notes.pdf", in: folder)
                #expect(file.url.lastPathComponent == "notes.pdf")
                #expect(try Data(contentsOf: file.url).count == 300_000)
                file.remove()
                #expect(isEmpty(folder))
            }
        }
    }

    /// Someone may save a video that they are watching, which has not come down whole.
    @Test(.timeLimit(.minutes(1)))
    func aFileThatIsBeingPlayedCanBeSaved() async throws {
        try await withProofServer { proof, session in
            let source = try await proof.mediaSource(server: .primary, sizeBytes: 30_000_000)
            guard case .attachment(let id) = source else { throw NeverHappened(line: #line) }
            let player = MediaReader(source, of: session)
            try await player.read(from: 0, to: 1_000) { _ in }
            try await withFolder { folder in
                let file = try await session.attachmentFile(id: id, name: "film.mp4", in: folder)
                #expect(try Data(contentsOf: file.url).count == 30_000_000)
            }
            try await player.read(from: 29_999_000) { _ in }
            await player.close()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNameCannotLeaveTheFolder() async throws {
        try await withProofServer { proof, session in
            guard
                case .attachment(let id) = try await proof.mediaSource(
                    server: .primary, sizeBytes: 10)
            else { throw NeverHappened(line: #line) }
            try await withFolder { folder in
                let file = try await session.attachmentFile(
                    id: id, name: "../../outside.txt", in: folder)
                let inside = folder.resolvingSymlinksInPath().path()
                #expect(file.url.resolvingSymlinksInPath().path().hasPrefix(inside))
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileThatTheServerDoesNotHaveFailsAndLeavesNothing() async throws {
        try await withProofServer { _, session in
            try await withFolder { folder in
                await #expect(throws: AttachmentFileError.failed(.gone)) {
                    try await session.attachmentFile(
                        id: "00000000-0000-7000-8000-000000000000", name: "a", in: folder)
                }
                #expect(isEmpty(folder))
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func cancellingLeavesNothing() async throws {
        try await withProofServer { proof, session in
            guard
                case .attachment(let id) = try await proof.mediaSource(
                    server: .primary, sizeBytes: 20_000_000)
            else { throw NeverHappened(line: #line) }
            try await withFolder { folder in
                // A busy machine can write all of it before it hears that nobody wants it any more.
                for _ in 1...5 {
                    let opening = Task {
                        try await session.attachmentFile(id: id, name: "large", in: folder)
                    }
                    try await eventually { !isEmpty(folder) }
                    opening.cancel()
                    guard let whole = try? await opening.value else {
                        return #expect(isEmpty(folder))
                    }
                    whole.remove()
                }
                Issue.record("it was always faster")
            }
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: [FfiProofLinkCard.post, .article])
    func aPictureOfAPageBecomesAFileThatSaysWhatItIs(page: FfiProofLinkCard) async throws {
        try await withCard(page, pictures: [.test("a.webp", mimeType: "image/webp")]) {
            session, row in
            let picture = try #require(row.previews.first?.card?.pictures.first)
            try await withFolder { folder in
                let file = try await session.file(of: .page(picture), in: folder)
                #expect(file.url.lastPathComponent == "image.webp")
                #expect(try Data(contentsOf: file.url) == .png)
            }
        }
    }
}
