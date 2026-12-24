//! One session's channels, in the SDK's order and with the unread marks it evaluated.

public import Observation
public import PapoFFI

/// The channels of one exact session. Another session gets a fresh list.
@MainActor
@Observable
public final class ChannelList {
    public private(set) var channels: [FfiChannelItem] = []

    /// Whether the SDK has said which channels there are. Until then an empty list means nothing.
    public private(set) var isLoaded = false

    public init() {}

    /// Follows the session's channels until it ends or the task is cancelled. A new call starts
    /// again from the current ones.
    public func follow(_ session: FfiSession) async throws {
        let subscription = session.observeChannels()
        let snapshot = subscription.snapshot()
        channels = snapshot.items
        isLoaded = snapshot.version != 0
        try await PapoModel.follow(subscription) { update in
            try self.channels.apply(update.diffs.map(\.listEdit))
            self.isLoaded = true
        }
    }
}
