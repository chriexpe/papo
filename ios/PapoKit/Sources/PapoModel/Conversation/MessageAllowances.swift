//! What the account may do with the messages of one conversation. The rule is the SDK's; this keeps
//! the channel's permissions at hand, so that a menu has its answer in the moment it opens.

public import Observation
public import PapoFFI

/// Keep one for as long as the conversation shows, and `follow` meanwhile.
@MainActor
@Observable
public final class MessageAllowances {
    /// Nil while they are not known, as without a connection.
    private var capabilities: FfiChannelCapabilities?

    private let session: FfiSession
    private let channelId: String
    private let userId: String

    public init(session: FfiSession, channelId: String) {
        self.session = session
        self.channelId = channelId
        userId = session.account().userId
    }

    /// Follows the channel's permissions until the SDK ends that or the task is cancelled. Nothing is
    /// known of them after that.
    public func follow() async throws {
        defer { capabilities = nil }
        let access = try session.observeCapabilities(channelId: channelId)
        update(access.snapshot().channel)
        try await PapoModel.follow(access) { self.update($0.channel) }
    }

    private func update(_ state: FfiChannelCapabilitiesState) {
        let known: FfiChannelCapabilities? =
            if case .available(let value) = state { value } else { nil }
        // Told of far more often than it changes, and every row on screen depends on it.
        if known != capabilities { capabilities = known }
    }

    /// Whether the account may take back this reaction, when it is its own, or else join it.
    public func mayToggle(_ reaction: MessageRow.Reaction) -> Bool {
        (reaction.isOwn ? capabilities?.removeReaction : capabilities?.addReaction) ?? false
    }

    /// Nil for a message that the server does not have. While the permissions are not known, only
    /// deleting an own message is allowed. While it is not known whether the message is pinned,
    /// `pinned` is nil, and it can be neither pinned nor unpinned.
    public func actions(for row: MessageRow, pinned: Bool? = nil) -> FfiMessageActions? {
        guard !row.isUnsent, let message = row.message else { return nil }
        // One that nobody answered may be gone already.
        let isBeingDeleted = row.deletion != nil && row.pending?.state != .failed
        return try? message.actions(
            userId: userId, deleting: isBeingDeleted, pinned: pinned, capabilities: capabilities)
    }
}
