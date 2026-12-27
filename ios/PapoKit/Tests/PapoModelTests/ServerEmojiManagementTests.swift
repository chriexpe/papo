//! Adding an emoji to a server and deleting one, and what the names of new ones have to be like.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct ServerEmojiManagementTests {
    private func withEmoji(
        _ names: [String], body: @MainActor (FfiProductionProof, OpenAccount) async throws -> Void
    ) async throws {
        try await withProof { proof in
            try await proof.makeAccountOwner(server: .primary)
            try await proof.setEmojis(names)
            let session = try await proof.login(server: .primary)
            try await session.online()
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            try await eventually {
                account.emojis.isLoaded && account.emojis.all.count == names.count
            }
            try await body(proof, account)
            following.cancel()
            await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureIsCutToTheSquareThatWasChosen() async throws {
        try await withEmoji([]) { _, account in
            let file = Data.png(width: 300, height: 100) { x, y in .noise(x, y) }
            let picture = try await account.session.choose(PickedFile(name: "a.png", bytes: file))
            #expect(!picture.staysWholeAsEmoji)
            let crop = PictureCrop(width: picture.width, height: picture.height, form: .fixed(1))
            try await account.emojiManagement.carryOut(.add(picture, crop, name: "noise"))
            try await eventually { account.emojis.all.map(\.name) == ["noise"] }
            let sent = try await account.session.pictureData(account.emojis.all[0].source)
            let read = try await account.session.choose(PickedFile(name: "b", bytes: sent))
            #expect(read.width == read.height)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aGifThatMovesGoesUpUnchanged() async throws {
        try await withEmoji([]) { _, account in
            let file = Data.movingGif(width: 6, height: 4)
            let picture = try await account.session.choose(PickedFile(name: "a.gif", bytes: file))
            #expect(picture.staysWholeAsEmoji)
            try await account.emojiManagement.carryOut(.add(picture, nil, name: "dance"))
            try await eventually { account.emojis.all.map(\.name) == ["dance"] }
            let sent = try await account.session.pictureData(account.emojis.all[0].source)
            #expect(sent == file)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aGifThatIsTooWideIsCut() async throws {
        try await withEmoji([]) { _, account in
            let limit = Int(emojiLimits().unchangedGifSidePx)
            for (width, stays) in [(limit, true), (limit + 1, false)] {
                let file = Data.movingGif(width: width, height: 4)
                let picture = try await account.session.choose(
                    PickedFile(name: "a.gif", bytes: file))
                #expect(picture.staysWholeAsEmoji == stays, "\(width)")
                guard !stays else { continue }
                let crop = PictureCrop(
                    width: picture.width, height: picture.height, form: .fixed(1))
                try await account.emojiManagement.carryOut(.add(picture, crop, name: "wide"))
                try await eventually { account.emojis.all.map(\.name) == ["wide"] }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aDeletedEmojiLeavesTheListAndAnotherStays() async throws {
        try await withEmoji(["cat", "dog"]) { proof, account in
            let cat = try #require(account.emojis.all.first { $0.name == "cat" })
            let hold = try await proof.holdServerRequest(
                server: .primary, request: .deleteEmoji(place: 0))
            let deleting = Task {
                try await account.emojiManagement.carryOut(.delete(id: cat.id, name: cat.name))
            }
            try await hold.started()
            #expect(account.emojiManagement.isChanging(.emoji(id: cat.id)))
            #expect(!account.emojiManagement.isChanging(.adding))
            hold.release()
            try await deleting.value
            try await eventually { account.emojis.all.map(\.name) == ["dog"] }
            #expect(!account.emojiManagement.isChanging(.emoji(id: cat.id)))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEmojiThatSomebodyElseDeletedIsNoFailure() async throws {
        try await withEmoji(["cat", "dog"]) { proof, account in
            let dog = try #require(account.emojis.all.first { $0.name == "dog" })
            try await proof.setEmojis(["cat"])
            try await account.emojiManagement.carryOut(.delete(id: dog.id, name: dog.name))
            try await eventually { account.emojis.all.map(\.name) == ["cat"] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedDeletionLeavesTheEmoji() async throws {
        try await withEmoji(["cat"]) { proof, account in
            let cat = account.emojis.all[0]
            try await proof.failNextServerRequest(
                server: .primary, request: .deleteEmoji(place: 0), status: 403)
            await #expect(throws: FfiOperationError.self) {
                try await account.emojiManagement.carryOut(.delete(id: cat.id, name: cat.name))
            }
            #expect(account.emojis.all.map(\.name) == ["cat"])
            #expect(!account.emojiManagement.isChanging(.emoji(id: cat.id)))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEmojiThatWasDeletedElsewhereIsGoneAfterReadingAgain() async throws {
        try await withEmoji(["cat", "dog"]) { proof, account in
            try await proof.setEmojis(["cat"])
            await account.emojiManagement.readAgain()
            try await eventually { account.emojis.all.map(\.name) == ["cat"] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNewNameIsWritableAndNotTaken() async throws {
        try await withEmoji(["cat"]) { _, account in
            let emojis = account.emojis
            let most = Int(emojiLimits().nameChars)
            #expect(emojis.problem(ofNew: "dog") == nil)
            #expect(emojis.problem(ofNew: "  ") == .empty)
            #expect(emojis.problem(ofNew: "cat") == .taken)
            #expect(emojis.problem(ofNew: "two cats") == .unwritable)
            #expect(emojis.problem(ofNew: ":dog:") == .unwritable)
            #expect(emojis.problem(ofNew: String(repeating: "a", count: most)) == nil)
            #expect(emojis.problem(ofNew: String(repeating: "a", count: most + 1)) == .tooLong)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theListIsByNameAndFindsPartsOfOne() async throws {
        try await withEmoji(["dog", "Cat", "cat_sad"]) { _, account in
            @MainActor func found(_ text: String) -> [String] {
                account.emojis.listed(matching: text).map(\.name)
            }
            #expect(found("") == ["Cat", "cat_sad", "dog"])
            #expect(found(" :cat ") == ["Cat", "cat_sad"])
            #expect(found("bird").isEmpty)
        }
    }
}

extension FfiProductionProof {
    fileprivate func setEmojis(_ names: [String]) async throws {
        try await setEmojis(
            server: .primary,
            emojis: names.map { FfiProofEmoji(name: $0, format: "png", image: .png) })
    }
}

extension Data {
    /// A GIF of two pictures, each of a single pixel somewhere on a canvas of this size.
    fileprivate static func movingGif(width: Int, height: Int) -> Data {
        func short(_ value: Int) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8)] }
        var bytes = Array("GIF89a".utf8)
        bytes += short(width) + short(height)
        // Two colours: black and white.
        bytes += [0x80, 0, 0, 0, 0, 0, 255, 255, 255]
        // Again and again.
        bytes += [0x21, 0xFF, 0x0B] + Array("NETSCAPE2.0".utf8)
        bytes += [3, 1, 0, 0, 0]
        for _ in 1...2 {
            // One pixel in the corner, shown for a tenth of a second.
            bytes += [0x21, 0xF9, 4, 0, 10, 0, 0, 0]
            bytes += [0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0]
            bytes += [2, 2, 0x44, 1, 0]
        }
        return Data(bytes + [0x3B])
    }
}
