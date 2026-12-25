//! A conversation on a loopback server that keeps reactions, for tests about them.

import PapoFFI

@testable import PapoModel

/// One message of an open conversation, and who reacts to it.
@MainActor
struct ReactedConversation {
    let proof: FfiProductionProof
    let session: FfiSession
    let channel: String
    /// The newest message, which somebody else wrote.
    let message: String
    let own: OwnReactions
    let window: ConversationWindow

    var row: MessageRow? { window.message(message) }
    var reactions: [MessageRow.Reaction] { row?.reactions ?? [] }

    /// Adds the account's reaction or takes it back, as a tap does.
    func toggle(_ emoji: FfiReactionEmoji) async throws {
        guard let row else { throw NeverHappened(line: #line) }
        try await session.toggleReaction(emoji, on: row)
    }

    /// Waits until the server has the account's last change of a reaction and the row shows it.
    func settled(_ emoji: FfiReactionEmoji, isOwn: Bool) async throws {
        try await eventually {
            !own.isWaiting(emoji, on: message)
                && isOwn == reactions.contains { $0.emoji == emoji && $0.isOwn }
        }
    }

    func react(member: UInt32, _ emoji: FfiReactionEmoji, add: Bool = true) async throws {
        try await proof.react(
            server: .primary, member: member, messageId: message, emoji: emoji, add: add)
    }
}

/// Lends the newest message of the first channel, to which nobody reacted yet.
@MainActor
func withReactions(
    members: UInt32 = 8, body: @MainActor (ReactedConversation) async throws -> Void
) async throws {
    try await withProofServer(members: members) { proof, session in
        try await proof.keepReactions(server: .primary)
        let own = OwnReactions()
        let following = Task { try await own.follow(session) }
        let channel = proof.channelIds(server: .primary)[0]
        try await session.withDrawnConversation(channel) { window, _ in
            guard let message = window.timeline.messageIds.last else {
                throw NeverHappened(line: #line)
            }
            try await body(
                ReactedConversation(
                    proof: proof, session: session, channel: channel, message: message, own: own,
                    window: window))
        }
        following.cancel()
        try await following.value
    }
}
