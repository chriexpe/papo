//! What a server says about itself to one of its accounts: its name, its people and how many of
//! them are online, and whether it can be reached. Its picture is a `Pictures` source.

public import Observation
public import PapoFFI

/// The facts of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class ServerFacts {
    /// Nil before the server first let the account in. Kept from last time while offline.
    public private(set) var server: FfiAdmittedServer?

    public let roster = Roster()

    /// Counts everyone who is not banned; nil while the list loads.
    public var peopleCount: Int? { roster.count }

    /// Nil while it is not known who is online, as without a connection.
    public var onlineCount: Int? { roster.onlineCount }

    public private(set) var connection = FfiConnectionState.connecting

    public init() {}

    /// Follows the session until it ends or the task is cancelled. A new call starts again from
    /// what is known then.
    public func follow(_ session: FfiSession) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.followServer(session) }
            group.addTask { try await self.roster.follow(session) }
            group.addTask { try await self.followConnection(session) }
            for try await _ in group {}
        }
    }

    private func followServer(_ session: FfiSession) async throws {
        let subscription = try session.observeServerMetadata()
        server = subscription.snapshot().server
        try await PapoModel.follow(subscription) { self.server = $0.server }
    }

    private func followConnection(_ session: FfiSession) async throws {
        try await PapoModel.follow(session.observeConnection()) { self.connection = $0.state }
    }
}
