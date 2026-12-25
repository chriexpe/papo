import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct MessageReactionsTests {
    private let thumb = FfiReactionEmoji.unicode(glyph: "👍")
    private let heart = FfiReactionEmoji.unicode(glyph: "❤️")

    private func total(_ emojiId: String?, _ unicode: String?, _ count: Int64?) -> FfiReactionTotal
    {
        FfiReactionTotal(emojiId: emojiId, unicode: unicode, count: count)
    }

    @Test func onlyWhatSomebodyReactedWithIsAReaction() {
        #expect(MessageRow.Reaction(total(nil, "👍", 0), own: []) == nil)
        #expect(MessageRow.Reaction(total(nil, "👍", nil), own: []) == nil)
        #expect(MessageRow.Reaction(total(nil, nil, 1), own: []) == nil)
        #expect(MessageRow.Reaction(total("a", "👍", 1), own: []) == nil)

        let own = FfiOwnReaction(id: nil, emojiId: "a", unicode: nil)
        let custom = MessageRow.Reaction(total("a", nil, 2), own: [own])
        #expect(custom?.emoji == .custom(emojiId: "a"))
        #expect(custom?.isOwn == true)
        #expect(MessageRow.Reaction(total(nil, "👍", 2), own: [own])?.isOwn == false)
    }

    @Test(.timeLimit(.minutes(1)))
    func reactingCountsAndReactingAgainTakesItBack() async throws {
        try await withReactions { conversation in
            try await conversation.react(member: 1, thumb)
            try await eventually { conversation.reactions == [.init(thumb, 1)] }

            try await conversation.toggle(thumb)
            try await eventually { conversation.reactions == [.init(thumb, 2, isOwn: true)] }
            try await conversation.settled(thumb, isOwn: true)
            try await conversation.toggle(heart)
            try await eventually {
                conversation.reactions == [
                    .init(thumb, 2, isOwn: true), .init(heart, 1, isOwn: true),
                ]
            }

            try await conversation.settled(heart, isOwn: true)
            try await conversation.toggle(heart)
            try await eventually { conversation.reactions == [.init(thumb, 2, isOwn: true)] }
            try await conversation.toggle(thumb)
            try await eventually { conversation.reactions == [.init(thumb, 1)] }
            #expect(conversation.own.refusals.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func addingAReactionThatIsThereAlreadyLeavesIt() async throws {
        try await withReactions { conversation in
            let row = try #require(conversation.row)
            try await conversation.session.addReaction(thumb, on: row)
            try await conversation.settled(thumb, isOwn: true)
            try await conversation.session.addReaction(thumb, on: row)
            try await conversation.session.addReaction(heart, on: row)
            try await conversation.settled(heart, isOwn: true)
            #expect(
                conversation.reactions == [
                    .init(thumb, 1, isOwn: true), .init(heart, 1, isOwn: true),
                ])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aReactionWaitsForTheServerBeforeItCanBeTakenBack() async throws {
        try await withReactions { conversation in
            let id = conversation.message
            try await conversation.react(member: 1, thumb)
            try await eventually { !conversation.reactions.isEmpty }
            let hold = try await conversation.proof.holdReaction(
                server: .primary, channel: 0, messageId: id)
            try await conversation.toggle(thumb)
            try await hold.started()
            try await eventually { conversation.own.isWaiting(thumb, on: id) }
            #expect(!conversation.own.isWaiting(heart, on: id))

            // Nothing: it would undo what is about to happen.
            try await conversation.toggle(thumb)
            #expect(conversation.reactions == [.init(thumb, 1)])
            hold.release()
            try await eventually { conversation.reactions == [.init(thumb, 2, isOwn: true)] }
            try await eventually { !conversation.own.isWaiting(thumb, on: id) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedReactionIsCountedForItsChannelAndForgotten() async throws {
        try await withReactions { conversation in
            // More kinds than these the server does not take.
            for code in 0x1F600..<0x1F614 {
                let glyph = String(try #require(Unicode.Scalar(code)))
                try await conversation.react(member: 1, .unicode(glyph: glyph))
            }
            try await conversation.toggle(thumb)
            try await eventually { conversation.own.refusals == [conversation.channel: 1] }
            let outgoing = conversation.session.outgoing()
            #expect(try await outgoing.unresolvedReactions().isEmpty)
            #expect(!conversation.reactions.contains { $0.emoji == thumb })
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nobodyMayReactWhileThePermissionsAreUnknown() async throws {
        try await withReactions { conversation in
            let allowances = MessageAllowances(
                session: conversation.session, channelId: conversation.channel)
            #expect(!allowances.mayToggle(.init(thumb, 1)))
            #expect(!allowances.mayToggle(.init(thumb, 1, isOwn: true)))
            let following = Task { try await allowances.follow() }
            try await eventually { allowances.mayToggle(.init(thumb, 1)) }
            #expect(allowances.mayToggle(.init(thumb, 1, isOwn: true)))

            // Chosen in a menu that was open already when the connection was lost.
            try await conversation.proof.setGatewayAvailable(server: .primary, available: false)
            try await conversation.proof.disconnectGateway(server: .primary)
            try await eventually { !allowances.mayToggle(.init(thumb, 1)) }
            await #expect(throws: ReactionNotAllowed.self) {
                try await conversation.toggle(thumb)
            }
            following.cancel()
            try await following.value
        }
    }
}

extension MessageRow.Reaction {
    fileprivate init(_ emoji: FfiReactionEmoji, _ count: Int64, isOwn: Bool = false) {
        self.init(emoji: emoji, count: count, isOwn: isOwn)
    }
}
