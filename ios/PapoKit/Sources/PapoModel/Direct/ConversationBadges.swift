//! What was not read yet in each conversation of one account, for a list that does not carry it as
//! the channels do: the direct conversations.

public import Observation
public import PapoFFI

/// The badges of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class ConversationBadges {
    private var byConversation: [String: UnreadBadge] = [:]

    /// Whether the server has said which channels and direct conversations the account has. Until
    /// then a missing one may only be unknown. Stays so when the account has to connect again: the
    /// lists keep what they had until the server answers.
    public private(set) var isComplete = false

    public init() {}

    /// Of a direct conversation, `mentions` counts every unread message: each is for this person.
    public subscript(channelId: String) -> UnreadBadge {
        byConversation[channelId, default: .none]
    }

    /// Follows the session until it ends or the task is cancelled. A new call starts again from
    /// what is known then.
    public func follow(_ session: FfiSession) async throws {
        // The first event is the current image.
        try await PapoModel.follow(session.observeConversationBadges()) { image in
            let badges = image.conversations.map { entry in
                let badge = UnreadBadge(
                    mentions: entry.badges.mentionCount, hasUnread: entry.badges.hasUnread)
                return (entry.channelId, badge)
            }
            self.byConversation = Dictionary(badges, uniquingKeysWith: { first, _ in first })
            if image.complete { self.isComplete = true }
        }
    }
}
