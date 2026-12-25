import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct SuggestionsTests {
    /// Someone who writes in a conversation of an account that knows its server's people.
    @MainActor
    private struct Writer {
        let account: OpenAccount
        let composer: Composer
        let suggestions: Suggestions

        /// Writes `text` in place of what is there, and `rest` behind the caret.
        func write(_ text: String, before rest: String = "", isWriting: Bool = true) {
            composer.editText {
                $0.edit(to: text + rest)
                $0.select(text.utf16.count..<text.utf16.count)
            }
            suggestions.update(isWriting: isWriting)
        }

        var names: [String] {
            suggestions.offered.map { suggestion in
                switch suggestion {
                case .person(_, let name, _): name
                case .everyone: "everyone"
                case .emoji(_, let name): name
                }
            }
        }
    }

    /// In the server's first channel, or in the direct conversation with a member who has the nickname
    /// "Lia Moreau". The server has an emoji of its own, "grape_soda".
    private func withWriter(
        inDirect isDirect: Bool = false, body: @MainActor (Writer) async throws -> Void
    ) async throws {
        try await withProof { proof in
            try await proof.setMemberProfile(
                server: .primary, member: 1,
                profile: FfiProofProfile(
                    nickname: "Lia Moreau", description: nil, roles: [], hasBanner: false))
            let direct = try await proof.setDirectConversations(server: .primary, members: [1])
            let session = try await proof.login(server: .primary)
            try await session.online()
            try await session.createEmoji("grape_soda")
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            try await eventually {
                account.people.members.contains { $0.nickname == "Lia Moreau" }
                    && !account.emojis.all.isEmpty && account.badges.isComplete
            }
            let composer = try account.composers.composer(
                for: isDirect ? direct[0] : proof.channelIds(server: .primary)[0])
            try await body(
                Writer(
                    account: account, composer: composer,
                    suggestions: Suggestions(for: composer, of: account)))
            following.cancel()
            await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAtOffersPeopleAndNarrowsThemDownAsTheirNameIsTyped() async throws {
        try await withWriter { writer in
            writer.write("hi")
            #expect(writer.suggestions.offered.isEmpty)
            writer.write("hi @")
            #expect(writer.names.count == writer.account.people.members.count)
            // The account may not notify everyone here.
            #expect(!writer.suggestions.offered.contains(.everyone))

            let lia = try #require(writer.account.people.members.first { $0.nickname != nil })
            let suggestion = Suggestion.person(
                userId: lia.id, name: "Lia Moreau", username: "member-00001")
            writer.write("hi @mor")
            #expect(writer.suggestions.offered == [suggestion])
            writer.write("hi @member-00001")
            #expect(writer.suggestions.offered == [suggestion])
            writer.write("hi @nobody")
            #expect(writer.suggestions.offered.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nobodyIsOfferedInsideCode() async throws {
        try await withWriter { writer in
            writer.write("run @member-00002")
            let chosen = try #require(writer.suggestions.offered.first)
            for (text, rest) in [("run `@member-00002", "`"), ("```\n@member-00002", "")] {
                writer.write(text, before: rest)
                #expect(writer.suggestions.offered.isEmpty, "\(text)")
                // Everyone would read the person's ID there.
                writer.suggestions.take(chosen)
                #expect(writer.composer.text.wireText == text + rest)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChosenPersonTakesThePlaceOfWhatWasTyped() async throws {
        try await withWriter { writer in
            writer.write("ask @member-00002", before: " about it")
            let chosen = try #require(writer.suggestions.offered.first)
            guard case .person(let userId, let name, _) = chosen else {
                throw NeverHappened(line: #line)
            }
            writer.suggestions.take(chosen)
            let text = writer.composer.text
            #expect(text.text == "ask @\(name) about it")
            #expect(text.mentions.map(\.userId) == [userId])
            #expect(text.wireText == "ask @mention(<@\(userId)>) about it")
            let caret = "ask @\(name) ".utf16.count
            #expect(text.selectionUtf16 == caret..<caret)

            writer.suggestions.update(isWriting: true)
            #expect(writer.suggestions.offered.isEmpty)
            // A second tap on the row as it goes.
            writer.suggestions.take(chosen)
            #expect(writer.composer.text == text)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nobodyIsOfferedInADirectConversation() async throws {
        try await withWriter(inDirect: true) { writer in
            writer.write("hi @mem")
            #expect(writer.suggestions.offered.isEmpty)
            writer.write("hi :grape")
            #expect(!writer.suggestions.offered.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aColonOffersTheServersEmojiBeforeThoseOfEveryDevice() async throws {
        try await withWriter { writer in
            let soda = writer.account.emojis.all[0]
            writer.write("some :grap")
            #expect(
                writer.suggestions.offered.first
                    == .emoji(.custom(emojiId: soda.id), name: "grape_soda"))
            #expect(
                writer.suggestions.offered.contains(.emoji(.unicode(glyph: "🍇"), name: "grapes")))
            for text in ["at 10:30", "some :", "some `:gr`", ":grape_soda:"] {
                writer.write(text)
                // The caret in the code, not behind it.
                writer.composer.editText { draft in
                    let end = draft.selectionUtf16.upperBound - (text.hasSuffix("`") ? 1 : 0)
                    draft.select(end..<end)
                }
                writer.suggestions.update(isWriting: true)
                #expect(writer.suggestions.offered.isEmpty, "\(text)")
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChosenEmojiIsWrittenAsItIsSent() async throws {
        try await withWriter { writer in
            let soda = writer.account.emojis.all[0]
            writer.write("a :gr", before: "!")
            writer.suggestions.take(.emoji(.unicode(glyph: "🍇"), name: "grapes"))
            #expect(writer.composer.text.text == "a 🍇 !")
            writer.write(":gr")
            writer.suggestions.take(.emoji(.custom(emojiId: soda.id), name: soda.name))
            #expect(writer.composer.text.wireText == ":grape_soda: ")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyTheFieldWithTheFocusIsOfferedSomething() async throws {
        try await withWriter { writer in
            writer.write("@", isWriting: false)
            #expect(writer.suggestions.offered.isEmpty)
            writer.suggestions.update(isWriting: true)
            #expect(!writer.suggestions.offered.isEmpty)
            writer.suggestions.update(isWriting: false)
            #expect(writer.suggestions.offered.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEditIsOfferedTheSameAsANewMessage() async throws {
        try await withWriter { writer in
            try await writer.composer.session.withDrawnConversation(writer.composer.channelId) {
                window, _ in
                writer.composer.startEditing(
                    try await window.arrival(of: "tea", from: writer.composer))
                writer.write("tea for @member-00003")
                writer.suggestions.take(try #require(writer.suggestions.offered.first))
                #expect(writer.composer.edit?.text.mentions.count == 1)
                #expect(writer.composer.draft.text.text.isEmpty)
                writer.composer.cancelEditing()
            }
        }
    }

    @Test func everyoneIsWrittenInWordsThatTheServerFinds() {
        #expect(Suggestion(.init(target: .everyone, name: "everyone", username: nil)) == .everyone)
        var draft = DraftText()
        draft.edit(to: "wake up @ev")
        draft.take(.everyone)
        #expect(draft.wireText == "wake up @everyone ")
        #expect(draft.mentions.isEmpty)
    }
}
