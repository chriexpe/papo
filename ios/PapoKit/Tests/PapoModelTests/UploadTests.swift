import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// A message with files, from the outbox to the server.
@MainActor
@Suite struct UploadTests {
    /// Sends `files` in one message, which the server holds until `body` releases it.
    private func withUpload(
        _ files: [PickedFile],
        body:
            @MainActor (
                FfiSession, FfiProofHold, _ unsent: @MainActor () -> MessageRow?
            ) async throws -> Void
    ) async throws {
        try await withComposer { proof, session, composer in
            try await session.withTimeline(channelId: composer.channelId) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                let hold = try await proof.holdSend(server: .primary, channel: 0)
                for file in files { composer.attach(name: file.name) { file } }
                try await eventually { composer.hasItsFiles }
                composer.send()
                try await hold.started()
                @MainActor func unsent() -> MessageRow? {
                    state.image?.rows.last { $0.message?.sendState != nil }?.message
                }
                try await eventually { unsent()?.sendState == .sending }
                try await body(session, hold, unsent)
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnsentMessageShowsItsFilesUntilTheServerHasIt() async throws {
        let film = Data("a film".utf8)
        try await withUpload([
            PickedFile(name: "photo.png", bytes: .png), PickedFile(name: "film.mov", bytes: film),
        ]) { session, hold, unsent in
            let row = try #require(unsent())
            #expect(
                row.unsentAttachments == [
                    UnsentAttachment(
                        name: "photo.png", kind: .image, size: .exact(widthPx: 1, heightPx: 1),
                        sizeBytes: UInt64(Data.png.count)),
                    UnsentAttachment(
                        name: "film.mov", kind: .video, size: .unknown,
                        sizeBytes: UInt64(film.count)),
                ])
            #expect(await session.unsentPictureData(0, of: row.id) == .png)
            hold.release()
            try await eventually { unsent() == nil }
            #expect(await session.unsentPictureData(0, of: row.id) == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aVideoOnItsWayHasItsSizeAndCanBeRead() async throws {
        let film = Data.film(width: 1920, height: 1080)
        try await withUpload([PickedFile(name: "film.mov", bytes: film)]) { session, hold, unsent in
            let row = try #require(unsent())
            #expect(row.unsentAttachments.map(\.isVideo) == [true])
            #expect(row.unsentAttachments.map(\.size) == [.exact(widthPx: 1920, heightPx: 1080)])
            let reader = try #require(await session.unsentVideo(0, of: row.id))
            #expect(try await reader.lengthBytes() == UInt64(film.count))
            try await reader.read(from: 0) { #expect($0 == film) }
            await reader.close()
            hold.release()
            try await eventually { unsent() == nil }
            #expect(await session.unsentVideo(0, of: row.id) == nil)
        }
    }

    /// So its row is as high while it goes as once the server has it.
    @Test(.timeLimit(.minutes(1)))
    func picturesOnTheirWayMakeAnAlbumToo() async throws {
        try await withUpload([
            PickedFile(name: "one.png", bytes: .png),
            PickedFile(name: "film.mov", bytes: Data("a film".utf8)),
            PickedFile(name: "two.png", bytes: .png),
        ]) { _, hold, unsent in
            let row = try #require(unsent())
            #expect(row.arrangement == FileArrangement(arePictures: [true, false, true]))
            #expect(row.arrangement.album == [0, 2])
            hold.release()
            try await eventually { unsent() == nil }
        }
    }

    /// A small photo is sent within moments, and the row may be a step behind.
    @Test(.timeLimit(.minutes(1)))
    func aRowThatIsReadLateStillKnowsItsPicture() async throws {
        let photo = PickedFile(name: "photo.png", bytes: .png)
        try await withUpload([photo]) { session, hold, unsent in
            let operation = try #require(unsent()?.pending)
            let item = FfiTimelineItem.localEcho(
                id: operation.id, operation: operation, reply: nil)
            let reader = TimelineRowReader(session)
            let before = await reader.rows([item])
            hold.release()
            try await eventually { unsent() == nil }
            let after = await reader.rows([item])
            #expect(before[0].message?.unsentAttachments.map(\.kind) == [.image])
            #expect(
                after[0].message?.unsentAttachments == before[0].message?.unsentAttachments)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aStoppedMessageKeepsItsFilesAndCanBeSentAgain() async throws {
        // More than the way to the server holds: what has left already cannot be called back.
        let film = PickedFile(name: "film.mov", bytes: Data(count: 32 * 1024 * 1024))
        try await withUpload([film]) { session, hold, unsent in
            let id = try #require(unsent()?.id)
            try await session.cancelUpload(localId: id)
            try await eventually { unsent()?.sendState == .refused }
            hold.release()
            let row = try #require(unsent())
            #expect(row.pending?.resending == .safe)
            #expect(row.unsentAttachments.map(\.sizeBytes) == [32 * 1024 * 1024])
            try await session.sendAgain(localId: id, accepting: .safe)
            try await eventually { unsent() == nil }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUploadTellsHowFarEachFileIs() async throws {
        let film = PickedFile(name: "film.mov", bytes: Data(count: 32 * 1024 * 1024))
        let photo = PickedFile(name: "photo.png", bytes: .png)
        try await withUpload([photo, film]) { session, hold, unsent in
            let outbox = Outbox()
            let following = Task { try await outbox.follow(session) }
            let id = try #require(unsent()?.id)
            try await eventually { outbox[file: 1, of: id] != nil }
            #expect(outbox[file: 0, of: id]?.totalBytes == UInt64(Data.png.count))
            // The server reads nothing yet, so the rest of the film waits here.
            let part = try #require(outbox[file: 1, of: id])
            #expect(part.totalBytes == 32 * 1024 * 1024 && part.fraction < 1)
            #expect(outbox[file: 0, of: "another message"] == nil)
            #expect(outbox[file: 2, of: id] == nil)
            let both = try #require(outbox[files: [0, 1], of: id])
            #expect(both.totalBytes == UInt64(Data.png.count) + 32 * 1024 * 1024)
            #expect(outbox[files: [], of: id] == nil && outbox[files: [2], of: id] == nil)
            hold.release()
            try await eventually { unsent() == nil }
            try await eventually { outbox[file: 1, of: id] == nil }
            following.cancel()
            try await following.value
        }
    }

    /// The app may be left at that very moment.
    @Test(.timeLimit(.minutes(1)))
    func aMessageThatWasJustSentIsKnownWithoutFollowing() async throws {
        let photo = PickedFile(name: "photo.png", bytes: .png)
        try await withUpload([photo]) { session, hold, unsent in
            let outbox = Outbox()
            #expect(!outbox.hasWork)
            try await outbox.catchUp(with: session)
            #expect(outbox.hasWork)
            hold.release()
            try await eventually { unsent() == nil }
            try await outbox.catchUp(with: session)
            #expect(!outbox.hasWork)
        }
    }

    /// The SDK sends the messages of a channel in order, and passes over none that did not go.
    @Test(.timeLimit(.minutes(1)))
    func aMessageBehindARefusedOneIsNoWork() async throws {
        let film = PickedFile(name: "film.mov", bytes: Data(count: 32 * 1024 * 1024))
        try await withUpload([film]) { session, hold, unsent in
            let stopped = try #require(unsent()?.pending)
            try await session.cancelUpload(localId: stopped.id)
            try await eventually { unsent()?.sendState == .refused }
            hold.release()
            let composer = try Composer(session: session, channelId: stopped.channelId)
            composer.editText { $0.edit(to: "never mind") }
            composer.send()
            await composer.saveNow()
            #expect(composer.problem == nil)
            let outbox = Outbox()
            try await outbox.catchUp(with: session)
            #expect(!outbox.hasWork)

            try await session.discardUnsent(localId: stopped.id)
            try await eventually { unsent() == nil }
        }
    }

    @Test func aFileWithoutBytesIsUpAtOnce() {
        #expect(FfiAttachmentProgress(bytesUploaded: 0, totalBytes: 0).fraction == 1)
        #expect(FfiAttachmentProgress(bytesUploaded: 1, totalBytes: 4).fraction == 0.25)
    }
}
