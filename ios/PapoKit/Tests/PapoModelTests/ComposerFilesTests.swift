import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ComposerFilesTests {
    private struct Lost: Error {}

    /// Waits until the row that `isIt` picks is there.
    private func row(
        in session: FfiSession, _ channelId: String,
        where isIt: @escaping @MainActor (MessageRow) -> Bool
    ) async throws -> MessageRow {
        var found: MessageRow?
        try await session.withConversation(channelId: channelId, at: .newest, config: .test) {
            window in
            let following = Task { try await window.follow() }
            try await eventually {
                found = window.timeline.image?.rows.lazy.compactMap(\.message).first(where: isIt)
                return found != nil
            }
            following.cancel()
            try await following.value
        }
        return try #require(found)
    }

    /// Waits until the server has a message with these files, and gives its text.
    private func text(
        ofMessageWith names: [String], in session: FfiSession, _ channelId: String
    ) async throws -> String? {
        try await row(in: session, channelId) {
            $0.message?.snapshot().attachments?.compactMap(\.originalFileName) == names
        }.message?.snapshot().content
    }

    // MARK: Sending

    @Test(.timeLimit(.minutes(1)))
    func filesGoTogetherWithOrWithoutText() async throws {
        try await withComposer { _, session, composer in
            composer.attach("a.jpg", "b.jpg")
            #expect(composer.canSend)
            try await eventually { composer.hasItsFiles }
            #expect(composer.draft.attachments.map(\.sizeBytes) == [14, 14])
            composer.send()
            #expect(composer.draft.attachments.isEmpty && !composer.canSend)
            #expect(
                try await text(
                    ofMessageWith: ["a.jpg", "b.jpg"], in: session, composer.channelId) == "")

            composer.attach("c.jpg")
            composer.editText { $0.edit(to: "look") }
            await composer.saveNow()
            composer.send()
            #expect(
                try await text(ofMessageWith: ["c.jpg"], in: session, composer.channelId) == "look")
            #expect(try await session.storedFileNames(composer).isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageDoesNotWaitForItsFiles() async throws {
        try await withComposer { _, session, composer in
            let gate = Gate()
            composer.attach("slow.jpg", behind: gate)
            composer.send()
            await composer.saveNow()
            #expect(composer.problem == nil)
            #expect(composer.draft.attachments.isEmpty)
            let waiting = try await row(in: session, composer.channelId) { $0.pending != nil }
            #expect(waiting.pending?.state == .preparing)

            await gate.open()
            // It went before the file could tell its own name.
            #expect(
                try await text(ofMessageWith: ["photo"], in: session, composer.channelId) == "")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageWhoseFileIsLostAfterwardsStopsWaiting() async throws {
        try await withComposer { _, session, composer in
            let gate = Gate()
            composer.attach(name: "photo") {
                await gate.pass()
                throw Lost()
            }
            // As a message that is held keeps it, which the outbox may have after all.
            let file = composer.draft.attachments[0]
            composer.send()
            await composer.saveNow()
            await gate.open()
            let row = try await row(in: session, composer.channelId) {
                $0.pending?.state == .failed
            }
            #expect(row.pending?.failure == .attachmentLost)
            #expect(composer.attachmentProblem == nil)
            withExtendedLifetime(file) {}
        }
    }

    /// The SDK copies two files at a time. A film can take minutes to come out of a photo library.
    @Test(.timeLimit(.minutes(1)))
    func filesThatAreStillFetchedHoldUpNoOther() async throws {
        try await withComposer { _, _, composer in
            let gate = Gate()
            composer.attach("1", "2", "3", behind: gate)
            composer.attach("quick.jpg")
            try await eventually {
                if case .ready = composer.draft.attachments[3].state { true } else { false }
            }
            await gate.open()
            try await eventually { composer.hasItsFiles }
            #expect(composer.fileNames == ["1", "2", "3", "quick.jpg"])
        }
    }

    /// The SDK copies two files at a time. Sending took places for files that are still fetched.
    @Test(.timeLimit(.minutes(1)))
    func filesOfADiscardedMessageHoldUpNoOther() async throws {
        try await withComposer { _, session, composer in
            let gate = Gate()
            composer.attach("1", "2", behind: gate)
            composer.send()
            await composer.saveNow()
            let waiting = try await row(in: session, composer.channelId) { $0.pending != nil }
            try await session.discardUnsent(localId: waiting.id)

            composer.attach("quick.jpg")
            try await eventually { composer.hasItsFiles }
            await gate.open()
        }
    }

    // MARK: Drafts

    @Test(.timeLimit(.minutes(1)))
    func aStoredDraftKeepsItsFilesWhenTheAppStartsAgain() async throws {
        /// Lets go of everything, as an app that ends does.
        func write(_ proof: FfiProductionProof) async throws -> FfiAccountId {
            let session = try await proof.login(server: .primary)
            let composer = try proof.composer(session)
            composer.attach("a.jpg", "b.jpg")
            try await eventually { composer.hasItsFiles }
            await composer.saveNow()
            return session.account()
        }
        try await withProof { proof in
            let account = try await write(proof)
            try await proof.client().shutDown()
            let client = try await proof.reopened()
            try await eventually { (try? client.session(account: account)) != nil }
            let again = try client.session(account: account)
            let reopened = try proof.composer(again)
            await reopened.load()
            #expect(reopened.fileNames == ["a.jpg", "b.jpg"])
            #expect(reopened.draft.attachments.map(\.sizeBytes) == [14, 14])
            #expect(reopened.canSend)
            guard case .ready(let file) = reopened.draft.attachments[0].state else {
                throw NeverHappened(line: #line)
            }
            #expect(try await again.pictureData(file) == Data("bytes of a.jpg".utf8))

            // The same files are stored and sent once more.
            reopened.attach("c.jpg")
            try await eventually { reopened.hasItsFiles }
            await reopened.saveNow()
            #expect(try await again.storedFileNames(reopened) == ["a.jpg", "b.jpg", "c.jpg"])
            reopened.send()
            let sent = try await text(
                ofMessageWith: ["a.jpg", "b.jpg", "c.jpg"], in: again, reopened.channelId)
            #expect(sent == "")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileIsStoredOnceItIsThere() async throws {
        try await withComposer { _, session, composer in
            let gate = Gate()
            composer.editText { $0.edit(to: "look") }
            composer.attach("quick.jpg")
            try await eventually { composer.hasItsFiles }
            composer.attach("slow.jpg", behind: gate)
            await composer.saveNow()
            #expect(try await session.storedFileNames(composer) == ["quick.jpg"])

            await gate.open()
            try await eventually { composer.hasItsFiles }
            await composer.saveNow()
            #expect(try await session.storedFileNames(composer) == ["quick.jpg", "slow.jpg"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func writingBeforeTheDraftIsReadKeepsItsFiles() async throws {
        try await withComposer { proof, session, writer in
            writer.editText { $0.edit(to: "earlier") }
            writer.attach("a.jpg")
            try await eventually { writer.hasItsFiles }
            await writer.saveNow()

            let composer = try proof.composer(session)
            composer.editText { $0.edit(to: "new") }
            composer.attach("b.jpg")
            await composer.load()
            #expect(composer.draft.text.text == "new")
            try await eventually { composer.hasItsFiles }
            #expect(composer.fileNames == ["a.jpg", "b.jpg"])
            await composer.saveNow()
            #expect(try await session.storedFileNames(composer) == ["a.jpg", "b.jpg"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileTakenOutIsForgotten() async throws {
        try await withComposer { _, session, composer in
            let gate = Gate()
            composer.attach("a.jpg")
            composer.attach("slow.jpg", behind: gate)
            try await eventually { composer.fileNames == ["a.jpg", "photo"] }
            let slow = composer.draft.attachments[1]
            composer.remove(slow)
            await gate.open()
            try await eventually { if case .failed(nil) = slow.state { true } else { false } }
            #expect(composer.fileNames == ["a.jpg"])
            #expect(composer.attachmentProblem == nil)

            composer.remove(composer.draft.attachments[0])
            #expect(!composer.canSend)
            await composer.saveNow()
            #expect(try await session.storedFileNames(composer).isEmpty)
        }
    }

    // MARK: Refused messages

    @Test(.timeLimit(.minutes(1)))
    func aRefusedMessageComesBackWithItsFiles() async throws {
        try await withComposer { _, session, composer in
            let tooLong = String(repeating: "a", count: 9000)
            let gate = Gate()
            composer.editText { $0.edit(to: tooLong) }
            composer.attach("a.jpg")
            try await eventually { composer.hasItsFiles }
            composer.attach("slow.jpg", behind: gate)
            composer.send()
            #expect(composer.draft.attachments.isEmpty)
            await composer.saveNow()
            #expect(composer.problem == .notQueued)
            #expect(composer.draft.text.text == tooLong)
            #expect(composer.fileNames == ["a.jpg", "photo"])

            composer.editText { $0.edit(to: "short") }
            await gate.open()
            try await eventually { composer.hasItsFiles }
            composer.send()
            let names = ["a.jpg", "slow.jpg"]
            #expect(
                try await text(ofMessageWith: names, in: session, composer.channelId) == "short")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageIsNotSentWithAFileThatWasLostBefore() async throws {
        try await withComposer { proof, session, composer in
            // One that nobody was told of here.
            let other = try proof.composer(session)
            other.attach(name: "photo") { throw Lost() }
            var draft = other.draft
            draft.text.edit(to: "look")
            try await eventually { other.draft.attachments.isEmpty }

            let sent = SentDraft(
                draft: draft, localId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab", sequence: 1)
            #expect(await composer.admit(sent) == .notAdmitted)
            composer.settle(sent, .notAdmitted)
            await composer.restoreHeld()
            #expect(composer.draft.text.text == "look")
            #expect(composer.draft.attachments.isEmpty)
            #expect(composer.attachmentProblem == .unreadable(name: "photo"))
            let requests = try await proof.requestCounts(server: .primary).outgoingRequests
            #expect(requests == 0)
        }
    }

    /// Nobody needs to be asked about it then, which can fail.
    @Test(.timeLimit(.minutes(1)))
    func aMessageThatWasNeverHandedOverIsNotSaidToBeUnsettled() async throws {
        try await withProofServer { proof, session in
            let composer = try proof.composer(session)
            composer.attach(name: "photo") { throw Lost() }
            let sent = SentDraft(
                draft: composer.draft, localId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab",
                sequence: 1)
            try await eventually { composer.draft.attachments.isEmpty }
            try await proof.client().shutDown()
            #expect(await composer.admit(sent) == .notAdmitted)
        }
    }

    /// The SDK copies two files at a time. Sending took places for files that are still fetched.
    @Test(.timeLimit(.minutes(1)))
    func filesTakenOutOfARefusedMessageHoldUpNoOther() async throws {
        try await withComposer { _, _, composer in
            let gate = Gate()
            composer.editText { $0.edit(to: String(repeating: "a", count: 9000)) }
            composer.attach("1", "2", behind: gate)
            composer.send()
            await composer.saveNow()
            #expect(composer.problem == .notQueued)
            for file in composer.draft.attachments { composer.remove(file) }
            composer.attach("quick.jpg")
            try await eventually { composer.hasItsFiles }
            #expect(composer.fileNames == ["quick.jpg"])
            await gate.open()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func filesOfAForgottenMessageHoldUpNoOther() async throws {
        try await withComposer { _, _, composer in
            let gate = Gate()
            composer.editText { $0.edit(to: String(repeating: "a", count: 9000)) }
            composer.attach("1", "2", behind: gate)
            composer.send()
            composer.editText { $0.edit(to: "newer") }
            await composer.saveNow()
            #expect(composer.heldCount == 1)
            composer.discardHeld()

            composer.attach("quick.jpg")
            try await eventually { composer.hasItsFiles }
            await gate.open()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aHeldMessageComesBackOnlyWithRoomForAllItsFiles() async throws {
        try await withComposer { proof, session, composer in
            let earlier = try proof.composer(session)
            let gate = Gate()
            earlier.attach("1", "2", "3", "4", "5", "6")
            try await eventually { earlier.hasItsFiles }
            composer.settle(
                SentDraft(
                    draft: earlier.draft, localId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab",
                    sequence: 1), .notAdmitted)
            composer.attach("7", "8", "9", "10", "11", behind: gate)
            #expect(composer.heldCount == 1)

            // Those still on their way count too, although no stored draft has them.
            await composer.restoreHeld()
            #expect(composer.problem == .notRestored)
            #expect(composer.heldCount == 1)
            #expect(composer.draft.attachments.count == 5)

            composer.remove(composer.draft.attachments[4])
            await composer.restoreHeld()
            #expect(composer.problem == nil)
            #expect(composer.heldCount == 0)
            #expect(composer.attachmentRoom == 0)
            #expect(try await session.storedFileNames(composer) == ["1", "2", "3", "4", "5", "6"])
            await gate.open()
            try await eventually { composer.hasItsFiles }
            #expect(composer.fileNames == (1...10).map(String.init))
        }
    }
}
