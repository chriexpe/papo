import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct SoundAskingTests {
    /// The server calls neither of them a sound. Its files keep their endings, by which iOS goes.
    @Test(.timeLimit(.minutes(1)))
    func theSoundsOfAMessageComeDownAsFilesOfTheirKind() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                let id = try await proof.publishSounds(server: .primary, channel: 0)
                @MainActor func row() -> MessageRow? {
                    state.image?.rows.lazy.compactMap(\.message).first { $0.id == id }
                }
                try await eventually { row() != nil }
                let sounds = try #require(row()?.attachments)

                #expect(sounds.map(\.showing) == [.sound, .sound])
                #expect(sounds.allSatisfy { $0.isSoundToAskAbout })
                for (sound, ending) in zip(sounds, ["m4a", "ogg"]) {
                    let file = try await session.attachmentFile(
                        id: try #require(sound.id), name: try #require(sound.originalFileName),
                        in: .temporaryDirectory)
                    defer { file.remove() }
                    #expect(file.url.pathExtension == ending)
                    let bytes = try Data(contentsOf: file.url)
                    #expect(Int64(bytes.count) == sound.sizeBytes)
                }
                following.cancel()
                try await following.value
            }
        }
    }

    @Test func aVeryLargeSoundIsNotDownloadedUnasked() {
        func sound(_ sizeBytes: Int64?, kind: FfiAttachmentKind = .audio) -> FfiAttachment {
            FfiAttachment(
                id: "1", mimeType: "audio/flac", originalFileName: nil, sizeBytes: sizeBytes,
                width: nil, height: nil, thumbnailId: nil, thumbnailWidth: nil,
                thumbnailHeight: nil, createdAt: nil, moderationStatus: nil, spoiler: nil,
                kind: kind, mediaSize: .unknown, moderation: .clean, hiddenUntilRevealed: false)
        }
        #expect(sound(40_000_000).isSoundToAskAbout)
        #expect(!sound(40_000_001).isSoundToAskAbout)
        #expect(!sound(nil).isSoundToAskAbout)
        #expect(!sound(1, kind: .file).isSoundToAskAbout)
    }

    /// So that its row stays as high when the server's copy takes its place.
    @Test(.timeLimit(.minutes(1)))
    func aSoundOnItsWayHasTheRoomThatTheServersCopyHas() async throws {
        try await withComposer { proof, session, composer in
            try await session.withDrawnConversation(composer.channelId) { window, _ in
                for name in ["voice.m4a", "plan.pdf"] {
                    let file = PickedFile(name: name, bytes: Data(name.utf8))
                    composer.attach(name: name) { file }
                }
                try await eventually { composer.hasItsFiles }
                let hold = try await proof.holdSend(server: .primary, channel: 0)
                composer.send()
                try await eventually { window.newestMessage?.sendState == .sending }
                let unsent = try #require(window.newestMessage?.unsentAttachments)
                #expect(unsent.map(\.hasRoomOfPlayer) == [true, false])

                hold.release()
                try await eventually {
                    window.newestMessage.map { $0.isOwn && $0.pending == nil } ?? false
                }
                let sent = try #require(window.newestMessage?.attachments)
                #expect(sent.map(\.isSoundToAskAbout) == [true, false])
            }
        }
    }

    @Test func aVeryLargeSoundOnItsWayIsAFileUnlessItIsCovered() {
        func sound(
            _ sizeBytes: UInt64?, kind: FfiAttachmentKind = .audio, isSpoiler: Bool = false
        ) -> UnsentAttachment {
            UnsentAttachment(
                name: "a", kind: kind, size: .unknown, sizeBytes: sizeBytes, isSpoiler: isSpoiler)
        }
        #expect(sound(40_000_000).hasRoomOfPlayer)
        #expect(!sound(40_000_001).hasRoomOfPlayer)
        // The cover of a sound is as high as its player, whatever is under it.
        #expect(sound(40_000_001, isSpoiler: true).hasRoomOfPlayer)
        // Its size is not known yet, and hardly any is that large.
        #expect(sound(nil).hasRoomOfPlayer)
        #expect(!sound(1, kind: .file, isSpoiler: true).hasRoomOfPlayer)
    }
}
