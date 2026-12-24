import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ComposerTests {
    private func withComposer(
        saveDelay: Duration = .seconds(600),
        body: @MainActor (FfiProductionProof, FfiSession, Composer) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let composer = try Composer(
                session: session, channelId: proof.channelIds(server: .primary)[0],
                saveDelay: saveDelay)
            await composer.load()
            try await body(proof, session, composer)
            await composer.saveNow()
        }
    }

    /// Another device's or window's draft: it makes the composer's next save and send stale.
    private func storeElsewhere(_ session: FfiSession, _ channelId: String) async throws {
        var draft = MessageDraft()
        draft.text.edit(to: "from elsewhere")
        _ = try await session.outgoing().saveDraft(
            channelId: channelId, body: draft.stored, atUs: 1, expectedRevision: nil)
    }

    /// Waits until the server has a message saying `content` and nothing is left unsent, and gives
    /// how many messages say it.
    private func arrivals(
        of content: String, in session: FfiSession, _ channelId: String
    ) async throws -> Int {
        var count = 0
        try await session.withConversation(channelId: channelId, at: .newest, config: .test) {
            window in
            let following = Task { try await window.follow() }
            try await eventually {
                let rows = window.timeline.image?.rows ?? []
                count = 0
                for case .message(_, let message, _, _, _) in rows
                where message.snapshot().content == content {
                    count += 1
                }
                return count > 0
                    && !rows.contains { if case .localEcho = $0 { true } else { false } }
            }
            following.cancel()
            try await following.value
        }
        return count
    }

    @Test(.timeLimit(.minutes(1)))
    func aSentMessageLeavesTheFieldAndReachesTheServer() async throws {
        try await withComposer { _, session, composer in
            composer.editText { $0.edit(to: "hello") }
            await composer.saveNow()
            composer.send()
            #expect(composer.draft.text.text.isEmpty)
            #expect(!composer.canSend)

            await composer.saveNow()
            #expect(composer.problem == nil)
            #expect(composer.draft.text.text.isEmpty)
            let stored = try await session.outgoing().draft(channelId: composer.channelId)
            #expect(stored?.body.message.content ?? "" == "")
            let count = try await arrivals(of: "hello", in: session, composer.channelId)
            #expect(count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnsentDraftComesBackWithItsMentionsAndReply() async throws {
        try await withComposer { proof, session, composer in
            let original = try proof.messageIds(server: .primary, channel: 0)[0]
            let person = try #require(
                try session.mentionSuggestions(channelId: composer.channelId, query: "").first {
                    if case .user = $0.target { true } else { false }
                })
            guard case .user(let userId) = person.target else { return }
            composer.editText { $0.mention(userId: userId, name: person.name, replacing: 0..<0) }
            composer.reply(to: .init(messageId: original, notifiesAuthor: false))
            await composer.saveNow()

            let reopened = try Composer(session: session, channelId: composer.channelId)
            await reopened.load()
            #expect(reopened.draft.text.text == "@\(person.name) ")
            #expect(reopened.draft.text.mentions == composer.draft.text.mentions)
            #expect(reopened.draft.reply == composer.draft.reply)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPauseInWritingStoresTheDraft() async throws {
        try await withComposer(saveDelay: .milliseconds(20)) { _, session, composer in
            composer.editText { $0.edit(to: "a") }
            composer.editText { $0.edit(to: "ab") }
            let outgoing = session.outgoing()
            var stored: String?
            while stored != "ab" {
                try await Task.sleep(for: .milliseconds(5))
                stored = try await outgoing.draft(channelId: composer.channelId)?.body.message
                    .content
                #expect(stored != "a")
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func writingWinsOverADraftStoredElsewhere() async throws {
        try await withComposer { _, session, composer in
            composer.editText { $0.edit(to: "one") }
            await composer.saveNow()
            try await storeElsewhere(session, composer.channelId)
            composer.editText { $0.edit(to: "one two") }
            await composer.saveNow()
            let stored = try await session.outgoing().draft(channelId: composer.channelId)
            #expect(stored?.body.message.content == "one two")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedMessageComesBackIntoTheField() async throws {
        try await withComposer { proof, _, composer in
            let tooLong = String(repeating: "a", count: 9000)
            composer.editText { $0.edit(to: tooLong) }
            composer.send()
            await composer.saveNow()
            #expect(composer.problem == .notQueued)
            #expect(composer.draft.text.text == tooLong)
            #expect(composer.heldCount == 0)
            #expect(composer.canSend)
            composer.editText { $0.edit(to: "short") }
            #expect(composer.problem == nil)
            let requests = try await proof.requestCounts(server: .primary).outgoingRequests
            #expect(requests == 0)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedMessageWaitsWhileSomethingElseIsWritten() async throws {
        try await withComposer { proof, session, composer in
            let original = try proof.messageIds(server: .primary, channel: 0)[0]
            composer.editText { $0.edit(to: "first") }
            composer.reply(to: .init(messageId: original))
            await composer.saveNow()
            try await storeElsewhere(session, composer.channelId)
            composer.send()
            composer.editText { $0.edit(to: "second") }
            await composer.saveNow()
            #expect(composer.problem == .notQueued)
            #expect(composer.draft.text.text == "second")
            #expect(composer.heldCount == 1)

            await composer.restoreHeld()
            #expect(composer.problem == nil)
            #expect(composer.draft.text.text == "first\nsecond")
            #expect(composer.draft.reply?.messageId == original)
            #expect(composer.heldCount == 0)
            let stored = try await session.outgoing().draft(channelId: composer.channelId)
            #expect(stored?.body.message.content == "first\nsecond")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageThatDoesNotFitTogetherStaysHeld() async throws {
        try await withComposer { _, _, composer in
            composer.editText { $0.edit(to: String(repeating: "a", count: 9000)) }
            composer.send()
            composer.editText { $0.edit(to: "second") }
            await composer.saveNow()
            #expect(composer.heldCount == 1)

            await composer.restoreHeld()
            #expect(composer.problem == .notRestored)
            #expect(composer.draft.text.text == "second")
            #expect(composer.heldCount == 1)
            composer.discardHeld()
            #expect(composer.heldCount == 0)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUncertainSendIsSettledByItsIdAndNeverSentTwice() async throws {
        try await withComposer { proof, session, composer in
            var draft = MessageDraft()
            draft.text.edit(to: "once")
            let sent = SentDraft(
                draft: draft, localId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab", sequence: 1)
            #expect(await composer.admit(sent) == .admitted)
            // The outbox refuses the same ID again without saying whether it was taken before.
            #expect(await composer.admit(sent) == .admitted)
            let count = try await arrivals(of: "once", in: session, composer.channelId)
            #expect(count == 1)
            let requests = try await proof.requestCounts(server: .primary).outgoingRequests
            #expect(requests == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationKeepsOneComposer() async throws {
        try await withProofServer { proof, session in
            let channels = proof.channelIds(server: .primary)
            let composers = Composers(session)
            let first = try composers.composer(for: channels[0])
            #expect(try composers.composer(for: channels[0]) === first)
            first.editText { $0.edit(to: "kept") }
            await composers.saveNow()
            let stored = try await session.outgoing().draft(channelId: channels[0])
            #expect(stored?.body.message.content == "kept")
            #expect(try composers.composer(for: channels[1]).draft.text.text.isEmpty)
        }
    }
}
