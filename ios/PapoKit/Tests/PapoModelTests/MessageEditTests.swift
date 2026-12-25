import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct MessageEditTests {
    private func withConversation(
        body:
            @MainActor (FfiProductionProof, FfiSession, ConversationWindow, Composer) async throws
            -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, _ in
                let composer = try Composer(session: session, channelId: channel)
                await composer.load()
                try await body(proof, session, window, composer)
                await composer.saveNow()
            }
        }
    }

    /// Waits until the outbox took the edit.
    private func save(_ composer: Composer) async throws {
        composer.saveEdit()
        try await eventually { composer.edit == nil }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEditReachesTheServerAndTheDraftComesBack() async throws {
        try await withConversation { proof, session, window, composer in
            let own = try await window.arrival(of: "tpyo", from: composer)
            let original = try #require(window.message(window.timeline.messageIds[0]))
            composer.editText { $0.edit(to: "something else") }
            composer.answer(original, notifying: false)

            composer.startEditing(own)
            #expect(composer.text.text == "tpyo")
            #expect(composer.target == own.id)
            composer.editText { $0.edit(to: "typo") }
            #expect(composer.draft.text.text == "something else")
            await composer.saveNow()
            let stored = try await session.outgoing().draft(channelId: composer.channelId)
            #expect(stored?.body.message.content == "something else")

            try await save(composer)
            #expect(composer.text.text == "something else")
            #expect(composer.target == original.id)
            try await eventually {
                guard let row = window.message(own.id) else { return false }
                return row.pending == nil && row.isEdited && row.wireText == "typo"
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEditGoesOnBehindItsTextAndTheDraftWhereItWasLeft() async throws {
        try await withConversation { _, _, window, composer in
            let own = try await window.arrival(of: "tea", from: composer)
            composer.editText {
                $0.edit(to: "something else")
                $0.select(4..<4)
            }
            composer.startEditing(own)
            #expect(composer.text.selectionUtf16 == 3..<3)
            composer.cancelEditing()
            #expect(composer.text.selectionUtf16 == 4..<4)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMentionStaysAMention() async throws {
        try await withConversation { _, session, window, composer in
            let person = try #require(
                try session.mentionSuggestions(channelId: composer.channelId, query: "").first {
                    if case .user = $0.target { true } else { false }
                })
            guard case .user(let userId) = person.target else { return }
            composer.editText { $0.mention(userId: userId, name: person.name, replacing: 0..<0) }
            let own = try await window.arrival(from: composer)

            composer.startEditing(own)
            #expect(composer.text.mentions.map(\.userId) == [userId])
            composer.editText { $0.edit(to: "ask " + $0.text) }
            let sent = composer.text.wireText
            try await save(composer)
            try await eventually {
                guard let row = window.message(own.id) else { return false }
                return row.pending == nil && row.wireText == sent
            }
            #expect(window.message(own.id)?.text.mentioned == [userId])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnchangedTextIsNotSentAndAnEmptyOneCannotBe() async throws {
        try await withConversation { _, session, window, composer in
            let own = try await window.arrival(of: "fine as it is", from: composer)
            composer.startEditing(own)
            composer.editText { $0.edit(to: " ") }
            #expect(composer.edit?.canBeSaved == false)
            composer.saveEdit()
            #expect(composer.edit?.isSaving == false)

            composer.editText { $0.edit(to: "fine as it is") }
            composer.saveEdit()
            #expect(composer.edit == nil)
            await composer.saveNow()
            #expect(try await session.outbox().operations.allSatisfy { $0.kind.isMessage })
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyAMessageWithAFileCanLoseItsText() async throws {
        try await withConversation { _, _, window, composer in
            let own = try await window.arrival(of: "look", from: composer)
            let file = FfiAttachment(
                id: "1", mimeType: nil, originalFileName: nil, sizeBytes: nil, width: nil,
                height: nil, thumbnailId: nil, thumbnailWidth: nil, thumbnailHeight: nil,
                createdAt: nil, moderationStatus: nil, spoiler: nil, kind: .image,
                mediaSize: .shape(widthPx: 3, heightPx: 2), moderation: .clean,
                hiddenUntilRevealed: false)
            composer.startEditing(
                MessageRow(
                    id: own.id, author: own.author, avatar: nil, isOwn: true, sentAt: nil,
                    isEdited: false, blocks: own.blocks, hidesText: false, attachments: [file],
                    embeds: [], reactions: [], reply: nil, highlight: nil, pending: nil,
                    message: own.message, writer: nil))
            composer.editText { $0.edit(to: "") }
            #expect(composer.edit?.canBeSaved == true)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatTheOutboxRefusesStaysInTheFieldUntilItIsGivenUp() async throws {
        try await withConversation { _, _, window, composer in
            let own = try await window.arrival(of: "short", from: composer)
            composer.startEditing(own)
            // The server takes 8,192 characters.
            composer.editText { $0.edit(to: String(repeating: "a", count: 9_000)) }
            composer.saveEdit()
            #expect(composer.edit?.isSaving == true)
            composer.cancelEditing()
            composer.saveEdit()
            try await eventually { composer.edit?.isRefused == true }
            #expect(composer.edit?.isSaving == false)
            #expect(composer.text.text.count == 9_000)
            #expect(window.message(own.id)?.pending == nil)

            composer.editText { $0.edit(to: "shorter") }
            #expect(composer.edit?.isRefused == false)
            composer.cancelEditing()
            #expect(composer.text.text.isEmpty)
            #expect(composer.target == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatIsWrittenWhileAnEditIsSavedStaysInTheField() async throws {
        try await withConversation { _, _, window, composer in
            let own = try await window.arrival(of: "one", from: composer)
            composer.startEditing(own)
            composer.editText { $0.edit(to: "one two") }
            composer.saveEdit()
            composer.editText { $0.edit(to: "one two three") }
            try await eventually { composer.edit?.isSaving == false }
            #expect(composer.text.text == "one two three")
            try await save(composer)
            try await eventually {
                guard let row = window.message(own.id) else { return false }
                return row.pending == nil && row.wireText == "one two three"
            }
        }
    }

    /// The first edit may fail after the second one was opened, and leave the old text.
    @Test(.timeLimit(.minutes(1)))
    func theTextOfAnEditThatIsOnItsWayIsSavedAgain() async throws {
        try await withConversation { proof, session, window, composer in
            let own = try await window.arrival(of: "old", from: composer)
            try await proof.setGatewayAvailable(server: .primary, available: false)
            try await proof.disconnectGateway(server: .primary)
            try await session.edit(messageId: own.id, channelId: composer.channelId, text: "new")
            try await eventually { window.message(own.id)?.edit == .underWay }

            composer.startEditing(try #require(window.message(own.id)))
            #expect(composer.text.text == "new")
            try await save(composer)
            #expect(try await session.outbox().operations.count { !$0.kind.isMessage } == 2)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func answeringAMessageEndsAnEditUnsaved() async throws {
        try await withConversation { _, _, window, composer in
            let own = try await window.arrival(of: "first", from: composer)
            composer.startEditing(own)
            composer.editText { $0.edit(to: "second") }
            composer.answer(own, notifying: true)
            #expect(composer.edit == nil)
            #expect(composer.target == own.id)
            #expect(composer.text.text.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEditOfADeletedMessageKeepsItsWordsButCannotBeSaved() async throws {
        try await withConversation { proof, session, window, composer in
            let own = try await window.arrival(of: "first", from: composer)
            composer.startEditing(own)
            composer.editText { $0.edit(to: "a long correction") }
            await composer.checkEdited(in: window)
            #expect(composer.edit?.canBeSaved == true)

            #expect(try await proof.deleteMessage(server: .primary, id: own.id))
            try await eventually { window.message(own.id) == nil }
            await composer.checkEdited(in: window)
            #expect(composer.edit?.isGone == true)
            #expect(composer.edit?.canBeSaved == false)
            composer.saveEdit()
            #expect(composer.edit?.isSaving == false)
            #expect(composer.text.text == "a long correction")
            #expect(try await session.outbox().operations.allSatisfy { $0.kind.isMessage })

            composer.cancelEditing()
            #expect(composer.edit == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFailedEditIsTriedAgainEditedAgainOrDiscarded() async throws {
        try await withConversation { _, session, window, composer in
            // By someone else, whose messages the server lets nobody edit.
            let id = try #require(window.timeline.messageIds.last)
            let before = try #require(window.message(id)?.wireText)
            try await session.edit(messageId: id, channelId: composer.channelId, text: "mine now")
            try await eventually { window.message(id)?.edit == .failed }
            let failed = try #require(window.message(id))
            #expect(failed.deletion == nil)

            try await session.changeAgain(localId: try #require(failed.pending?.id))
            try await eventually {
                guard let again = window.message(id), let pending = again.pending else {
                    return false
                }
                return pending.attempts == 2 && again.edit == .failed
            }

            // Unchanged, it still differs from what the server has.
            let dropping = Task { try await session.dropOutdatedChanges() }
            composer.startEditing(failed)
            #expect(composer.text.text == "mine now")
            try await save(composer)
            try await eventually {
                guard let next = window.message(id) else { return false }
                return next.edit == .failed && next.pending?.id != failed.pending?.id
            }

            let last = try #require(window.message(id)?.pending?.id)
            try await session.discardUnsent(localId: last)
            try await eventually { window.message(id)?.pending == nil }
            #expect(window.message(id)?.wireText == before)
            dropping.cancel()
            try await dropping.value
        }
    }
}

extension FfiSession {
    /// What the outbox holds now.
    fileprivate func outbox() async throws -> FfiOutgoingSnapshot {
        let subscription = try await outgoing().observe()
        defer { subscription.cancel() }
        return try #require(try await subscription.next())
    }
}

extension FfiOperationKind {
    fileprivate var isMessage: Bool { if case .message = self { true } else { false } }
}
