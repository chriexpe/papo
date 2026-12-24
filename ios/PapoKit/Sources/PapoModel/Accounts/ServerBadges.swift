//! What every saved server has that was not read yet, for its row and for the way to the others.

public import Observation
public import PapoFFI

/// The badges of one client's servers, each as the account it shows sees them. A server that is
/// signed out has none.
@MainActor
@Observable
public final class ServerBadges {
    private var byServer: [String: UnreadBadge] = [:]

    public init() {}

    public subscript(serverId: String) -> UnreadBadge { byServer[serverId, default: .none] }

    /// Every server's but this one's together, which the screen shows already.
    public func elsewhere(than serverId: String?) -> UnreadBadge {
        let others = byServer.filter { $0.key != serverId }.values
        return UnreadBadge(
            mentions: others.reduce(0) { $0 + $1.mentions },
            // Not when the part that is not known is a server without any mention so far.
            mayBeMore: others.contains { $0.mentions > 0 && $0.mayBeMore },
            hasUnread: others.contains(where: \.hasUnread))
    }

    /// Follows the client until it closes or the task is cancelled. A new call starts again from
    /// what is known then.
    public func follow(_ client: FfiClient) async throws {
        let subscription = client.observeServerBadges()
        show(subscription.snapshot())
        try await PapoModel.follow(subscription) { self.show($0) }
    }

    /// Channels only: a direct message is not found on its server.
    private func show(_ badges: FfiServerBadges) {
        let servers = badges.snapshot().servers.map { entry in
            let channels = entry.badges.channels
            return (
                entry.serverId,
                UnreadBadge(mentions: channels.mentionCount, hasUnread: channels.hasUnread)
            )
        }
        byServer = Dictionary(servers, uniquingKeysWith: { first, _ in first })
    }
}
