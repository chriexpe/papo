import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct AnsweringTests {
    /// A composer beside its conversation, in the proof server's first channel.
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

    @Test(.timeLimit(.minutes(1)))
    func theAccountsSettingIsFollowed() async throws {
        try await withProofServer { _, session in
            let setting = ReplyDefault()
            let following = Task { try await setting.follow(session) }
            _ = try await session.operations().changeNotificationSwitch(
                change: .notifyReply(value: false))
            try await eventually { !setting.notifiesAuthor }
            _ = try await session.operations().changeNotificationSwitch(
                change: .notifyReply(value: true))
            try await eventually { setting.notifiesAuthor }
            following.cancel()
            try await following.value
        }
    }

    @Test func theLastAnswerCountsWhileTheAccountsSettingIsUnknown() {
        let setting = ReplyDefault()
        #expect(setting.notifiesAuthor)
        setting.learn(
            .known(
                settings: .init(
                    enabled: true, mentions: true, messagePreview: true, sound: true,
                    notifyReply: false)))
        setting.learn(.unknown)
        #expect(!setting.notifiesAuthor)
    }

    @Test(.timeLimit(.minutes(1)))
    func anAnswerKeepsWhatIsWrittenAndStartsWithTheAccountsSetting() async throws {
        try await withConversation { _, session, window, composer in
            composer.editText { $0.edit(to: "sounds good") }
            let original = try #require(window.newestMessage)
            composer.answer(original, notifying: false)
            #expect(composer.target == original.id)
            #expect(composer.draft.reply == .init(messageId: original.id, notifiesAuthor: false))
            #expect(composer.draft.text.text == "sounds good")

            await composer.saveNow()
            let stored = try await session.outgoing().draft(channelId: composer.channelId)
            #expect(stored?.body.message.replyTo == .remote(id: original.id))
            #expect(stored?.body.message.notifyReply == false)
        }
    }

    /// The row is there in the moment the person chooses it, before the window was asked.
    @Test(.timeLimit(.minutes(1)))
    func aLoadedMessageIsKnownAtOnceAsItIsWhenLookedUp() async throws {
        try await withConversation { _, _, window, _ in
            let row = try #require(window.newestMessage)
            let lookedUp = await window.original(row.id)
            guard case .known(let author, let avatar, let snippet) = lookedUp,
                case .known(let atOnce, let picture, let words) = window.loadedOriginal(row.id)
            else { throw NeverHappened(line: #line) }
            #expect(atOnce == author && picture == avatar && words == snippet)
            #expect(window.loadedOriginal("0b6f5f8e-2a3c-4d1e-9f00-1234567890ab") == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func choosingTheSameMessageAgainKeepsTheSwitch() async throws {
        try await withConversation { _, _, window, composer in
            let original = try #require(window.newestMessage)
            composer.answer(original, notifying: true)
            composer.reply(to: .init(messageId: original.id, notifiesAuthor: false))
            composer.answer(original, notifying: true)
            #expect(composer.draft.reply?.notifiesAuthor == false)

            let other = try #require(window.message(window.timeline.messageIds[0]))
            composer.answer(other, notifying: true)
            #expect(composer.draft.reply == .init(messageId: other.id, notifiesAuthor: true))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoeverAnswersThemselvesHasNoSwitch() async throws {
        try await withConversation { _, _, window, composer in
            let own = try await window.arrival(of: "first", from: composer)
            composer.answer(own, notifying: false)
            #expect(composer.draft.reply == .init(messageId: own.id, notifiesAuthor: nil))

            let answer = try await window.arrival(of: "second", from: composer)
            #expect(answer.reply?.messageId == own.id)
            #expect(composer.target == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aReplyEndsWhenItsOriginalIsDeletedAndTheTextStays() async throws {
        try await withConversation { proof, session, window, composer in
            let row = try #require(window.newestMessage)
            composer.editText { $0.edit(to: "too late") }
            composer.answer(row, notifying: true)
            guard case .known = await composer.original(in: window) else {
                Issue.record("not known")
                return
            }
            #expect(composer.target == row.id)

            #expect(try await proof.deleteMessage(server: .primary, id: row.id))
            try await eventually { window.message(row.id) == nil }
            guard case .deleted = await composer.original(in: window) else {
                Issue.record("not deleted")
                return
            }
            #expect(composer.target == nil)
            #expect(await composer.original(in: window) == nil)
            let sent = try await window.arrival(from: composer)
            #expect(sent.wireText == "too late" && sent.reply == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anOriginalIsKnownUntilItIsDeleted() async throws {
        try await withConversation { proof, _, window, _ in
            let row = try #require(window.newestMessage)
            guard case .known(let author, _, let snippet) = await window.original(row.id) else {
                Issue.record("not known")
                return
            }
            #expect(author == row.author)
            if case .text = snippet {} else { Issue.record("no text") }

            #expect(try await proof.deleteMessage(server: .primary, id: row.id))
            try await eventually { window.message(row.id) == nil }
            guard case .deleted = await window.original(row.id) else {
                Issue.record("not deleted")
                return
            }
            let nobody = await window.original("0b6f5f8e-2a3c-4d1e-9f00-1234567890ab")
            guard case .unknown = nobody else {
                Issue.record("known")
                return
            }
        }
    }
}
