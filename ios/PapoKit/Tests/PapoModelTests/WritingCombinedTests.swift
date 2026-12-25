import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// A reply, an edit and files share one field: what one of them does while another is there.
@MainActor
@Suite struct WritingCombinedTests {
    private struct Lost: Error {}

    /// More than the server takes, so that the outbox refuses the message.
    private static let tooLong = String(repeating: "a", count: 9_000)

    private func withConversation(
        body:
            @MainActor (FfiProductionProof, FfiSession, ConversationWindow, Composer) async throws
            -> Void
    ) async throws {
        try await withComposer { proof, session, composer in
            try await session.withDrawnConversation(composer.channelId) { window, _ in
                try await body(proof, session, window, composer)
            }
        }
    }

    private func files(of row: MessageRow) -> [String] {
        row.attachments.compactMap(\.originalFileName)
    }

    // MARK: A reply with files

    @Test(.timeLimit(.minutes(1)))
    func aReplyTakesItsFilesAlong() async throws {
        try await withConversation { _, _, window, composer in
            let original = try #require(window.newestMessage)
            composer.attach("a.jpg")
            composer.answer(original, notifying: true)
            try await eventually { composer.hasItsFiles }
            let sent = try await window.arrival(from: composer)
            #expect(files(of: sent) == ["a.jpg"])
            #expect(sent.reply?.messageId == original.id)
            #expect(composer.target == nil)
            #expect(composer.draft.attachments.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedReplyComesBackWhole() async throws {
        try await withConversation { _, _, window, composer in
            let original = try #require(window.newestMessage)
            composer.answer(original, notifying: false)
            composer.attach("a.jpg")
            composer.editText { $0.edit(to: Self.tooLong) }
            composer.send()
            #expect(composer.target == nil)
            await composer.saveNow()
            #expect(composer.problem == .notQueued)
            #expect(composer.draft.reply == .init(messageId: original.id, notifiesAuthor: false))
            try await eventually { composer.hasItsFiles }

            composer.editText { $0.edit(to: "short") }
            let sent = try await window.arrival(from: composer)
            #expect(sent.reply?.messageId == original.id)
            #expect(files(of: sent) == ["a.jpg"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aHeldReplyBringsItsFilesAndItsOriginalBack() async throws {
        try await withConversation { proof, session, window, composer in
            let original = try #require(window.newestMessage)
            let earlier = try proof.composer(session)
            earlier.answer(original, notifying: false)
            earlier.attach("a.jpg")
            earlier.editText { $0.edit(to: "first") }
            try await eventually { earlier.hasItsFiles }
            composer.settle(
                SentDraft(
                    draft: earlier.draft, localId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab",
                    sequence: 1), .notAdmitted)
            composer.attach("b.jpg")
            composer.editText { $0.edit(to: "second") }
            try await eventually { composer.hasItsFiles }
            #expect(composer.heldCount == 1)
            #expect(composer.target == nil)

            await composer.restoreHeld()
            #expect(composer.problem == nil)
            #expect(composer.target == original.id)
            #expect(composer.fileNames == ["a.jpg", "b.jpg"])
            let sent = try await window.arrival(from: composer)
            #expect(sent.reply?.messageId == original.id)
            #expect(files(of: sent) == ["a.jpg", "b.jpg"])
            #expect(sent.wireText.contains("first") && sent.wireText.contains("second"))
        }
    }

    // MARK: An edit beside files

    @Test(.timeLimit(.minutes(1)))
    func aFileThatIsLostDuringAnEditLeavesTheEditAlone() async throws {
        try await withConversation { _, session, window, composer in
            let own = try await window.arrival(of: "tpyo", from: composer)
            let gate = Gate()
            composer.attach("good.jpg", behind: gate)
            composer.attach(name: "bad.jpg") {
                await gate.pass()
                throw Lost()
            }
            composer.editText { $0.edit(to: "look") }
            composer.startEditing(own)
            composer.editText { $0.edit(to: "typo") }
            await gate.open()
            try await eventually { composer.fileNames == ["good.jpg"] && composer.hasItsFiles }
            #expect(composer.text.text == "typo")
            #expect(composer.edit?.canBeSaved == true)

            composer.saveEdit()
            try await eventually { composer.edit == nil }
            // Told once the field shows the files again.
            #expect(composer.attachmentProblem == .unreadable(name: "bad.jpg"))
            #expect(composer.text.text == "look")
            await composer.saveNow()
            #expect(try await session.storedFileNames(composer) == ["good.jpg"])
            try await eventually { window.message(own.id)?.pending == nil }
            #expect(files(of: try #require(window.message(own.id))).isEmpty)

            let sent = try await window.arrival(from: composer)
            #expect(files(of: sent) == ["good.jpg"])
            #expect(sent.wireText == "look")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedMessageComesBackBehindAnEdit() async throws {
        try await withConversation { _, _, window, composer in
            let own = try await window.arrival(of: "tpyo", from: composer)
            composer.attach("a.jpg")
            composer.editText { $0.edit(to: Self.tooLong) }
            composer.send()
            composer.startEditing(own)
            await composer.saveNow()
            #expect(composer.problem == .notQueued)
            #expect(composer.heldCount == 0)
            #expect(composer.text.text == "tpyo")

            composer.editText { $0.edit(to: "typo") }
            composer.saveEdit()
            try await eventually { composer.edit == nil }
            #expect(composer.problem == .notQueued)
            #expect(composer.text.text == Self.tooLong)
            #expect(composer.fileNames.count == 1)
        }
    }

    // MARK: Messages of only files

    @Test(.timeLimit(.minutes(1)))
    func aMessageOfOnlyFilesCanGetATextAndLoseItAgain() async throws {
        try await withConversation { _, session, window, composer in
            let allowances = MessageAllowances(session: session, channelId: composer.channelId)
            let permissions = Task { try await allowances.follow() }
            composer.attach("a.jpg")
            try await eventually { composer.hasItsFiles }
            let own = try await window.arrival(from: composer)
            try await eventually { allowances.actions(for: own)?.edit == true }

            composer.startEditing(own)
            #expect(composer.text.text.isEmpty)
            composer.saveEdit()
            #expect(composer.edit == nil)

            for text in ["look", ""] {
                composer.startEditing(try #require(window.message(own.id)))
                composer.editText { $0.edit(to: text) }
                composer.saveEdit()
                try await eventually {
                    guard let row = window.message(own.id) else { return false }
                    return composer.edit == nil && row.pending == nil && row.isEdited
                        && row.wireText == text && files(of: row) == ["a.jpg"]
                }
            }
            permissions.cancel()
            try await permissions.value
        }
    }

    /// Everything that needs the server's copy waits for it. Stopping is with the files.
    @Test(.timeLimit(.minutes(1)))
    func aMessageOfOnlyFilesOffersNothingUntilItStopped() async throws {
        try await withConversation { proof, session, window, composer in
            let hold = try await proof.holdSend(server: .primary, channel: 0)
            composer.attach(megabytes: 32)
            try await eventually { composer.hasItsFiles }
            composer.send()
            try await hold.waitStarted()
            try await eventually { window.newestMessage?.sendState == .sending }
            #expect(window.newestMessage?.menu(allowed: nil).isEmpty == true)

            let id = try #require(window.newestMessage?.id)
            try await session.cancelUpload(localId: id)
            try await eventually { window.newestMessage?.sendState == .refused }
            hold.release()
            #expect(
                window.newestMessage?.menu(allowed: nil) == [[.offer(.retry)], [.offer(.discard)]])
            try await session.discardUnsent(localId: id)
        }
    }

    /// Files take their time, and the original may be deleted meanwhile.
    @Test(.timeLimit(.minutes(1)))
    func anAnswerToAMessageThatIsGoneByThenCannotBeSentAgain() async throws {
        try await withConversation { proof, session, window, composer in
            let original = try #require(window.newestMessage)
            let hold = try await proof.holdSend(server: .primary, channel: 0)
            composer.answer(original, notifying: true)
            composer.attach("a.jpg")
            composer.editText { $0.edit(to: "look") }
            try await eventually { composer.hasItsFiles }
            composer.send()
            try await hold.waitStarted()
            #expect(try await proof.deleteMessage(server: .primary, id: original.id))
            hold.release()
            try await eventually { window.newestMessage?.sendState == .refused }
            try await eventually {
                if case .deleted? = window.newestMessage?.reply?.original { true } else { false }
            }
            let refused = try #require(window.newestMessage)
            #expect(refused.pending?.failure == .rejected(status: 404))
            #expect(refused.resending == nil)
            #expect(refused.menu(allowed: nil) == [[.offer(.copyText)], [.offer(.discard)]])
            try await session.discardUnsent(localId: refused.id)
        }
    }

    // MARK: In a direct conversation

    @Test(.timeLimit(.minutes(1)))
    func aDirectConversationThatWasClosedKeepsTheEditAndTheFiles() async throws {
        try await withProofServer { proof, session in
            let channel = try await proof.setDirectConversations(server: .primary, members: [1])[0]
            let theirs = try await proof.publishDirectMessages(
                server: .primary, member: 1, count: 1)[0]
            let composer = try Composer(session: session, channelId: channel)
            await composer.load()
            let allowances = MessageAllowances(session: session, channelId: channel)
            try await withVisit(session, channel) { visit, screen in
                let permissions = Task { try await allowances.follow() }
                try await eventually { screen.hasDrawn }
                let window = try #require(visit.stage?.window)
                let original = try #require(window.message(theirs))
                try await eventually { allowances.actions(for: original)?.reply == true }
                composer.answer(original, notifying: true)
                composer.attach("a.jpg")
                try await eventually { composer.hasItsFiles }
                let own = try await window.arrival(from: composer)
                #expect(own.reply?.messageId == theirs)
                #expect(files(of: own) == ["a.jpg"])
                #expect(allowances.actions(for: own)?.edit == true)

                composer.attach("b.jpg")
                composer.answer(original, notifying: true)
                try await eventually { composer.hasItsFiles }
                composer.startEditing(own)
                composer.editText { $0.edit(to: "look") }
                _ = try await proof.setDirectConversations(server: .primary, members: [])
                try await proof.disconnectGateway(server: .primary)
                try await eventually {
                    visit.content(during: nil, isListed: false) == .closed(.channelRemoved)
                }
                await composer.saveNow()

                _ = try await proof.setDirectConversations(server: .primary, members: [1])
                try await proof.disconnectGateway(server: .primary)
                try await eventually {
                    visit.listedAgain()
                    return visit.content(during: nil, isListed: true) == .messages
                }
                let again = try #require(visit.stage?.window)
                await composer.checkEdited(in: again)
                #expect(composer.edit?.canBeSaved == true)
                composer.saveEdit()
                try await eventually { again.message(own.id)?.wireText == "look" }
                try await eventually { again.message(own.id)?.pending == nil }
                #expect(composer.target == theirs)
                let next = try await again.arrival(from: composer)
                #expect(files(of: next) == ["b.jpg"])
                #expect(next.reply?.messageId == theirs)

                try await eventually { allowances.actions(for: next)?.delete == .author }
                try await session.delete(messageId: next.id, channelId: channel)
                try await eventually { again.message(next.id) == nil }
                #expect(again.message(own.id) != nil)
                permissions.cancel()
                try? await permissions.value
            }
            await composer.saveNow()
        }
    }
}
