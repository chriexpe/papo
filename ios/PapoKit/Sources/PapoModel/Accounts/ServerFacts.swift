//! What a server says about itself to one of its accounts: its name, how many people it has, how
//! many are online, and whether it can be reached. Its picture is a `Pictures` source.

public import Observation
public import PapoFFI

/// The facts of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class ServerFacts {
    /// Nil before the server first let the account in. Kept from last time while offline.
    public private(set) var server: FfiAdmittedServer?

    /// Counts everyone who is not banned; nil while the list loads.
    public private(set) var peopleCount: Int?

    /// Nil while it is not known who is online, as without a connection.
    public private(set) var onlineCount: Int?

    public private(set) var connection = FfiConnectionState.connecting

    @ObservationIgnored private var groups = Groups()

    public init() {}

    /// Follows the session until it ends or the task is cancelled. A new call starts again from
    /// what is known then.
    public func follow(_ session: FfiSession) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.followServer(session) }
            group.addTask { try await self.followPeople(session) }
            group.addTask { try await self.followConnection(session) }
            for try await _ in group {}
        }
    }

    private func followServer(_ session: FfiSession) async throws {
        let subscription = try session.observeServerMetadata()
        server = subscription.snapshot().server
        try await PapoModel.follow(subscription) { self.server = $0.server }
    }

    private func followPeople(_ session: FfiSession) async throws {
        let subscription = session.observeMemberGroups()
        let snapshot = subscription.snapshot()
        groups = Groups(
            unsorted: snapshot.unsorted, online: snapshot.online, offline: snapshot.offline)
        count(as: snapshot.kind)
        try await PapoModel.follow(subscription) { update in
            try self.groups.apply(update)
            self.count(as: update.kind)
        }
    }

    private func followConnection(_ session: FfiSession) async throws {
        try await PapoModel.follow(session.observeConnection()) { self.connection = $0.state }
    }

    /// Equal counts tell no one: presence changes often, and seldom what is shown here.
    private func count(as kind: FfiMemberGroupKind) {
        let people = kind == .loading ? nil : groups.count
        let online = kind == .grouped ? groups.online.count : nil
        if peopleCount != people { peopleCount = people }
        if onlineCount != online { onlineCount = online }
    }
}

/// The people as the SDK groups them. Nobody is in two groups.
private struct Groups {
    var unsorted: [FfiListedMember] = []
    var online: [FfiListedMember] = []
    var offline: [FfiListedMember] = []

    var count: Int { unsorted.count + online.count + offline.count }

    mutating func apply(_ update: FfiMemberGroupUpdate) throws(SdkListError) {
        try unsorted.apply(update.unsorted.map(\.listEdit))
        try online.apply(update.online.map(\.listEdit))
        try offline.apply(update.offline.map(\.listEdit))
    }
}
