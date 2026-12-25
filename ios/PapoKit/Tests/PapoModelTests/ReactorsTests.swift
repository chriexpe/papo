import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ReactorsTests {
    private let thumb = FfiReactionEmoji.unicode(glyph: "👍")
    private let heart = FfiReactionEmoji.unicode(glyph: "❤️")
    private let fire = FfiReactionEmoji.unicode(glyph: "🔥")

    /// Opens the account with its people, which the list needs for the names.
    private func withAccount(
        _ session: FfiSession, body: @MainActor (OpenAccount) async throws -> Void
    ) async throws {
        let account = OpenAccount(session)
        let following = Task { await account.follow() }
        try await body(account)
        following.cancel()
        await following.value
    }

    @Test(.timeLimit(.minutes(1)))
    func youComeFirstAndThenTheOthersAsTheyReacted() async throws {
        try await withReactions { conversation in
            try await conversation.react(member: 2, thumb)
            try await conversation.react(member: 3, heart)
            try await conversation.react(member: 1, thumb)
            try await conversation.toggle(thumb)
            try await eventually { conversation.reactions.first?.count == 3 }
            try await withAccount(conversation.session) { account in
                let reactors = Reactors(of: account, emoji: thumb)
                #expect(reactors.people.isEmpty)
                await reactors.load(try #require(conversation.row))
                let you = conversation.session.account().userId
                let first = try #require(reactors.people.first)
                #expect(first.you && first.userId == you)
                let others = reactors.people.dropFirst().map(\.userId)
                try await eventually {
                    others.compactMap(account.people.name) == ["member-00002", "member-00001"]
                }
                #expect(!reactors.hasMore && !reactors.isLoading && !reactors.hasFailed)

                await reactors.choose(heart)
                let heart = reactors.people.map(\.userId)
                #expect(heart.compactMap(account.people.name) == ["member-00003"])
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aListOfReactionsThatChangedIsReadAnew() async throws {
        try await withReactions { conversation in
            try await conversation.react(member: 1, thumb)
            try await conversation.react(member: 2, heart)
            try await eventually { conversation.reactions.count == 2 }
            try await withAccount(conversation.session) { account in
                let reactors = Reactors(of: account, emoji: thumb)
                await reactors.load(try #require(conversation.row))
                #expect(reactors.people.count == 1)

                try await conversation.toggle(thumb)
                try await conversation.settled(thumb, isOwn: true)
                await reactors.load(try #require(conversation.row))
                #expect(reactors.people.map(\.you) == [true, false])

                // Whoever looks at an emoji that is gone looks at one that is there.
                try await conversation.toggle(thumb)
                try await conversation.settled(thumb, isOwn: false)
                try await conversation.react(member: 1, thumb, add: false)
                try await eventually { conversation.reactions.map(\.emoji) == [heart] }
                await reactors.load(try #require(conversation.row))
                #expect(reactors.emoji == heart)
                #expect(reactors.people.count == 1)
            }
        }
    }

    /// The server's first page holds a hundred, whatever they reacted with.
    @Test(.timeLimit(.minutes(1)))
    func moreThanAPageOfPeopleAreReadOnWhenAsked() async throws {
        try await withReactions(members: 104) { conversation in
            for member in UInt32(0)..<103 { try await conversation.react(member: member, thumb) }
            try await conversation.react(member: 103, heart)
            try await eventually { conversation.reactions.map(\.count) == [103, 1] }
            try await withAccount(conversation.session) { account in
                let reactors = Reactors(of: account, emoji: thumb)
                await reactors.load(try #require(conversation.row))
                #expect(reactors.people.count == 100)
                #expect(reactors.hasMore)
                await reactors.loadMore()
                #expect(reactors.people.count == 103)
                #expect(!reactors.hasMore)

                // Nobody on the first page reacted with this one, so it is not where this ends.
                let others = Reactors(of: account, emoji: heart)
                await others.load(try #require(conversation.row))
                #expect(others.people.count == 1)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aListThatCannotBeReadKeepsItsPeopleAndSaysSo() async throws {
        try await withReactions { conversation in
            try await conversation.react(member: 1, thumb)
            try await eventually { !conversation.reactions.isEmpty }
            try await withAccount(conversation.session) { account in
                let reactors = Reactors(of: account, emoji: thumb)
                await reactors.load(try #require(conversation.row))
                #expect(!reactors.hasFailed)

                // The server knows nothing of who reacted to a message that is gone.
                #expect(
                    try await conversation.proof.deleteMessage(
                        server: .primary, id: conversation.message))
                await reactors.retry()
                #expect(reactors.hasFailed && !reactors.isLoading)
                #expect(reactors.people.count == 1)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aListOutlivesItsConnection() async throws {
        try await withReactions { conversation in
            let session = conversation.session
            try await conversation.react(member: 1, thumb)
            try await conversation.react(member: 2, heart)
            try await eventually { conversation.reactions.count == 2 }
            try await withAccount(session) { account in
                let reactors = Reactors(of: account, emoji: thumb)
                await reactors.load(try #require(conversation.row))
                let before = session.generation()
                try await conversation.proof.disconnectGateway(server: .primary)
                try await eventually { session.generation() != before }
                try await session.online()

                await reactors.choose(heart)
                #expect(!reactors.hasFailed)
                try await eventually {
                    reactors.people.map(\.userId).compactMap(account.people.name)
                        == ["member-00002"]
                }
            }
        }
    }

    /// Two pages that split one emoji's people, as the server may.
    @Test(.timeLimit(.minutes(1)))
    func choosingAnEmojiReadsOnUntilSomebodyShows() async throws {
        try await withProof { proof in
            try await proof.prepareReactors(server: .primary, channel: 0)
            let session = try await proof.login(server: .primary)
            try await session.online()
            let channel = proof.channelIds(server: .primary)[0]
            let message = try proof.messageIds(server: .primary, channel: 0)[0]
            try await session.withDrawnConversation(channel, at: .messageId(message)) { window, _ in
                try await eventually { window.message(message)?.reactions.count == 2 }
                let row = try #require(window.message(message))
                try await withAccount(session) { account in
                    let reactors = Reactors(of: account, emoji: thumb)
                    await reactors.load(row)
                    #expect(reactors.people.map(\.you) == [true, false])
                    #expect(!reactors.hasMore)
                    await reactors.choose(fire)
                    #expect(reactors.people.map(\.you) == [false])
                }
            }
        }
    }
}
