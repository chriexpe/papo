import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct AttachmentFileTests {
    init() {
        // The server runs in this process and goes on writing to a connection that was dropped.
        // On Linux that ends a program that does not ignore the signal, as Rust's own do.
        signal(SIGPIPE, SIG_IGN)
    }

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
                let opening = Task {
                    try await session.attachmentFile(id: id, name: "large", in: folder)
                }
                try await eventually { !isEmpty(folder) }
                opening.cancel()
                await #expect(throws: (any Error).self) { try await opening.value }
                #expect(isEmpty(folder))
            }
        }
    }
}
