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

    /// A composer that did not read the stored draft, `text`, yet.
    private func withStoredDraft(
        _ text: String,
        body: @MainActor (FfiProductionProof, FfiSession, Composer) async throws -> Void
    ) async throws {
        try await withComposer { proof, session, writer in
            writer.editText { $0.edit(to: "earlier") }
            await writer.saveNow()
            writer.editText { $0.edit(to: text) }
            await writer.saveNow()
            let composer = try Composer(session: session, channelId: writer.channelId)
            try await body(proof, session, composer)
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
                count = rows.count { $0.message?.message?.snapshot().content == content }
                return count > 0
                    && !rows.contains { if case .unsent = $0.id { true } else { false } }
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
    func aReplyChosenBeforeTheDraftIsReadKeepsItsText() async throws {
        try await withStoredDraft("a long draft") { proof, session, composer in
            let original = try proof.messageIds(server: .primary, channel: 0)[0]
            composer.reply(to: .init(messageId: original))
            await composer.saveNow()
            #expect(composer.draft.text.text == "a long draft")
            #expect(composer.draft.reply?.messageId == original)
            let stored = try await session.outgoing().draft(channelId: composer.channelId)
            #expect(stored?.body.message.content == "a long draft")
            #expect(stored?.body.message.replyTo == .remote(id: original))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageSentBeforeTheDraftIsReadLeavesTheDraft() async throws {
        try await withStoredDraft("a long draft") { _, session, composer in
            composer.editText { $0.edit(to: "quick") }
            composer.send()
            await composer.saveNow()
            #expect(composer.problem == nil)
            #expect(composer.draft.text.text == "a long draft")
            let stored = try await session.outgoing().draft(channelId: composer.channelId)
            #expect(stored?.body.message.content == "a long draft")
            let count = try await arrivals(of: "quick", in: session, composer.channelId)
            #expect(count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageRefusedBeforeTheEmptiedDraftIsReadComesBack() async throws {
        try await withStoredDraft("") { _, _, composer in
            let tooLong = String(repeating: "a", count: 9000)
            composer.editText { $0.edit(to: tooLong) }
            composer.send()
            await composer.saveNow()
            #expect(composer.problem == .notQueued)
            #expect(composer.draft.text.text == tooLong)
            #expect(composer.heldCount == 0)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func writingBeforeTheDraftIsReadReplacesIt() async throws {
        try await withStoredDraft("a long draft") { _, session, composer in
            composer.editText { $0.edit(to: "new") }
            await composer.load()
            await composer.saveNow()
            #expect(composer.draft.text.text == "new")
            let stored = try await session.outgoing().draft(channelId: composer.channelId)
            #expect(stored?.body.message.content == "new")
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
            #expect(composer.heldCount == 0 && composer.problem == nil)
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
    func aMessageThatMayBeInTheOutboxDoesNotComeBackIntoTheField() async throws {
        try await withComposer { _, session, composer in
            composer.editText { $0.edit(to: "once") }
            // Nobody can say what is in the outbox of a closed session.
            try await session.auth().logout()
            composer.send()
            await composer.saveNow()
            #expect(composer.problem == .unsettled)
            #expect(composer.draft.text.text.isEmpty && !composer.canSend)
            #expect(composer.heldCount == 1)

            await composer.restoreHeld()
            #expect(composer.problem == .notRestored)
            #expect(composer.heldCount == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aHeldMessageThatIsInTheOutboxAfterAllIsDropped() async throws {
        try await withComposer { proof, session, composer in
            var draft = MessageDraft()
            draft.text.edit(to: "once")
            let sent = SentDraft(
                draft: draft, localId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab", sequence: 1)
            #expect(await composer.admit(sent) == .admitted)
            composer.settle(sent, nil)
            #expect(composer.heldCount == 1)

            await composer.restoreHeld()
            #expect(composer.problem == nil)
            #expect(composer.heldCount == 0)
            #expect(composer.draft.text.text.isEmpty)
            let count = try await arrivals(of: "once", in: session, composer.channelId)
            #expect(count == 1)
            let requests = try await proof.requestCounts(server: .primary).outgoingRequests
            #expect(requests == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageHeldWhileOthersAreRestoredStaysHeld() async throws {
        try await withComposer { _, _, composer in
            func sent(_ text: String, _ localId: String) -> SentDraft {
                var draft = MessageDraft()
                draft.text.edit(to: text)
                return SentDraft(draft: draft, localId: localId, sequence: 1)
            }
            let queued = sent("queued already", "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab")
            #expect(await composer.admit(queued) == .admitted)
            composer.settle(sent("never queued", "0b6f5f8e-2a3c-4d1e-9f00-1234567890ac"), nil)
            let restoring = Task { await composer.restoreHeld() }
            // Lets it begin, up to where it asks the outbox.
            await Task.yield()
            composer.settle(queued, nil)
            await restoring.value

            #expect(composer.draft.text.text == "never queued")
            #expect(composer.heldCount == 1)
            #expect(composer.problem == .unsettled)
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
