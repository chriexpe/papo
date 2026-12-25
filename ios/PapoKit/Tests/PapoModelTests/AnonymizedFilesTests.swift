import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// The setting "Anonymize new attachments", from the file that is picked to what the server has.
@MainActor
@Suite struct AnonymizedFilesTests {
    /// Runs `body` with a field for whose new files the setting is on.
    private func withAnonymizing(
        body: @MainActor (FfiProductionProof, FfiSession, Composer) async throws -> Void
    ) async throws {
        let name = "AnonymizedFilesTests." + UUID().uuidString
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let settings = DeviceSettings(store: store)
        try await withComposer(settings: settings) { proof, session, composer in
            settings.anonymizesAttachments = true
            try await body(proof, session, composer)
        }
    }

    private func isRandom(_ name: String) -> Bool {
        name.wholeMatch(of: /[a-z0-9]{15}\.png/) != nil
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureGoesWithoutItsMetadataAndATextAsItIs() async throws {
        try await withAnonymizing { _, session, composer in
            let photo = try await composer.attached("IMG_0042.png", .commentedPng)
            let text = try await composer.attached("notes.txt", Data("flour".utf8))
            try await eventually { !photo.isUndecided && !text.isUndecided }
            #expect(photo.options.removesMetadata && isRandom(photo.name))
            #expect(!text.options.removesMetadata && text.name == "notes.txt")

            let shown = composer.fileNames
            let files = try await composer.sentFiles(in: session)
            #expect(files.map(\.originalFileName) == shown)
            #expect(files.map(\.sizeBytes) == [Int64(Data.png.count), 5])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onePictureCanGoAsItIs() async throws {
        try await withAnonymizing { _, session, composer in
            let photo = try await composer.attached("IMG_0042.png", .commentedPng)
            try await eventually { !photo.isUndecided }
            var options = photo.options
            options.removeMetadata(false)
            composer.apply(options, to: photo)

            let files = try await composer.sentFiles(in: session)
            #expect(files.map(\.originalFileName) == ["IMG_0042.png"])
            #expect(files.map(\.sizeBytes) == [Int64(Data.commentedPng.count)])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageThatIsSentBeforeItsPictureIsThereKeepsToTheSetting() async throws {
        try await withAnonymizing { _, session, composer in
            let gate = Gate()
            composer.attach(name: "Photo.png") {
                await gate.pass()
                return PickedFile(name: "IMG_0042.png", bytes: .commentedPng)
            }
            composer.attach(name: "notes.txt") {
                PickedFile(name: "notes.txt", bytes: Data("flour".utf8))
            }
            let files = try await composer.sentFiles(in: session) { await gate.open() }
            #expect(files.count == 2)
            #expect(isRandom(files.first?.originalFileName ?? ""))
            #expect(files.last?.originalFileName == "notes.txt")
            #expect(files.map(\.sizeBytes) == [Int64(Data.png.count), 5])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureThatCannotBeCleanedIsRefusedUntilItMayGoAsItIs() async throws {
        try await withAnonymizing { _, session, composer in
            let photo = try await composer.attached("IMG_0042.heic", .heicHead)
            composer.send()
            try await eventually { composer.problem != nil }
            #expect(composer.problem == .metadataStays)

            // It says so for as long as nothing changes, and its options offer the way out.
            #expect(composer.draft.attachments.map(\.id) == [photo.id])
            try await eventually { !photo.isUndecided }
            #expect(composer.problem == .metadataStays && photo.options.removesMetadata)
            var options = photo.options
            options.removeMetadata(false)
            composer.apply(options, to: photo)
            #expect(composer.problem == nil)
            let files = try await composer.sentFiles(in: session)
            #expect(files.map(\.sizeBytes) == [Int64(Data.heicHead.count)])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureThatCannotBeCleanedStaysHereAlsoWhenItsMessageWentAhead() async throws {
        try await withAnonymizing { _, session, composer in
            try await session.withTimeline(channelId: composer.channelId) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                let gate = Gate()
                composer.attach(name: "Photo.heic") {
                    await gate.pass()
                    return PickedFile(name: "IMG_0042.heic", bytes: .heicHead)
                }
                composer.send()
                await gate.open()
                try await eventually {
                    let row = state.image?.rows.last { $0.message?.sendState != nil }?.message
                    return row?.sendState == .refused && row?.resending == nil
                }
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatWasUndecidedInAStoredDraftIsDecidedOnceItIsRead() async throws {
        try await withAnonymizing { proof, session, writer in
            let photo = try await writer.attached("IMG_0042.png", .commentedPng)
            try await eventually { !photo.isUndecided }
            photo.options = AttachmentOptions(name: "IMG_0042.png")
            photo.options.leaveMetadataOpen()
            writer.editText { $0.edit(to: "Bread") }
            await writer.saveNow()

            // The setting does not matter any more: the file was attached under it.
            let composer = try proof.composer(session)
            await composer.load()
            let restored = try #require(composer.draft.attachments.first)
            try await eventually { !restored.isUndecided }
            #expect(restored.options.removesMetadata && isRandom(restored.name))
        }
    }
}
