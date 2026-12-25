import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// A stored draft of which files are missing from the folder where the SDK keeps them.
@MainActor
@Suite struct LostDraftFilesTests {
    /// Stores a draft with `text` and `names`, deletes the files `lost` of it, and runs `body` with
    /// a field that did not read it yet.
    private func withDraft(
        _ text: String, files names: [String], lost: [String],
        body: @MainActor (FfiSession, Composer) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("papo-kit-\(UUID().uuidString)")
        try await withProof(directory: directory) { proof in
            let session = try await proof.login(server: .primary)
            let writer = try proof.composer(session)
            writer.editText { $0.edit(to: text) }
            for name in names { writer.attach(name) }
            try await eventually { writer.hasItsFiles }
            await writer.saveNow()
            for name in lost { try delete(Data("bytes of \(name)".utf8), in: directory) }
            try await body(session, try proof.composer(session))
        }
    }

    /// Deletes the one file with these bytes.
    private func delete(_ bytes: Data, in directory: URL) throws {
        let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
        let urls = files?.compactMap { $0 as? URL } ?? []
        let file = try #require(urls.first { (try? Data(contentsOf: $0)) == bytes })
        try FileManager.default.removeItem(at: file)
    }

    @Test(.timeLimit(.minutes(1)))
    func aDraftComesBackAndNamesTheFileItLost() async throws {
        try await withDraft("look", files: ["a.jpg", "b.jpg"], lost: ["a.jpg"]) {
            session, composer in
            await composer.load()
            #expect(composer.draft.text.text == "look")
            #expect(composer.fileNames == ["b.jpg"])
            #expect(composer.attachmentProblem == .unreadable(name: "a.jpg"))
            #expect(composer.canSend)

            // Said once: it is no longer part of the draft.
            await composer.saveNow()
            let stored = try await session.storedFileNames(composer)
            #expect(stored == ["b.jpg"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aDraftOfNothingButLostFilesSaysSo() async throws {
        try await withDraft("", files: ["a.jpg", "b.jpg"], lost: ["a.jpg", "b.jpg"]) {
            _, composer in
            await composer.load()
            #expect(composer.draft.attachments.isEmpty && !composer.canSend)
            #expect(composer.attachmentProblem == .several(count: 2))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aLostFileDoesNotKeepNewWritingFromBeingStored() async throws {
        try await withDraft("earlier", files: ["a.jpg"], lost: ["a.jpg"]) { session, composer in
            composer.editText { $0.edit(to: "new") }
            await composer.saveNow()
            let stored = try await session.outgoing().draft(channelId: composer.channelId)
            #expect(stored?.body.message.content == "new")
            #expect(stored?.body.message.attachments.isEmpty == true)
        }
    }
}
