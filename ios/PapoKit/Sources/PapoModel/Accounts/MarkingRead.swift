//! Marking a channel as read without opening it. Direct conversations are left out: the SDK marks
//! only what the server lists as a channel.

public enum MarkingReadFailure: Error {
    /// The SDK marks nothing while it checks whether the account may still read the channel.
    case stillUnread
}

extension OpenAccount {
    /// Marks everything in this channel as read, also what the reader skipped there before. It is
    /// stored on this device once this returns, and the server hears of it soon after.
    ///
    /// Throws what kept the SDK from storing it, and `MarkingReadFailure` when it marked nothing.
    public func markRead(channelId: String) async throws {
        let hasMarked = try await session.markChannelRead(channelId: channelId)
        if !hasMarked, isUnread(channelId) { throw MarkingReadFailure.stillUnread }
    }

    private func isUnread(_ channelId: String) -> Bool {
        channels.channels.contains { $0.id == channelId && $0.badge.hasUnread }
    }
}
