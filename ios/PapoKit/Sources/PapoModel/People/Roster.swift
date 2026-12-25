//! Everyone on a server as the People panel lists them: who is there and who is not, in the SDK's
//! groups and order. What a row says of someone is the screen's.

public import Observation
public import PapoFFI

/// The people of one exact session who are not banned. Another session gets a fresh object.
@MainActor
@Observable
public final class Roster {
    public enum Listing: Equatable, Sendable {
        /// The list is not known yet.
        case loading
        /// By name, while it is not known who is there, as without a connection.
        case ungrouped([FfiListedMember])
        /// Those who are there, also away or busy, and those who are not.
        case grouped(online: [FfiListedMember], offline: [FfiListedMember])
    }

    public private(set) var listing = Listing.loading

    /// Nil while the list loads.
    public private(set) var count: Int?

    /// Nil while it is not known who is there.
    public private(set) var onlineCount: Int?

    @ObservationIgnored private var groups = Groups()

    public init() {}

    /// Someone as they are listed just now; nil for a banned or unknown person.
    public subscript(userId: String) -> FfiListedMember? {
        switch listing {
        case .loading: nil
        case .ungrouped(let everyone): everyone.first { $0.member.id == userId }
        case .grouped(let online, let offline):
            online.first { $0.member.id == userId } ?? offline.first { $0.member.id == userId }
        }
    }

    /// Follows the session's people until it ends or the task is cancelled. A new call starts
    /// again from the current ones.
    public func follow(_ session: FfiSession) async throws {
        let subscription = session.observeMemberGroups()
        let snapshot = subscription.snapshot()
        groups = Groups(
            unsorted: snapshot.unsorted, online: snapshot.online, offline: snapshot.offline)
        show(as: snapshot.kind)
        try await PapoModel.follow(subscription) { update in
            try self.groups.apply(update)
            self.show(as: update.kind)
        }
    }

    private func show(as kind: FfiMemberGroupKind) {
        listing =
            switch kind {
            case .loading: .loading
            case .unsorted: .ungrouped(groups.unsorted)
            case .grouped: .grouped(online: groups.online, offline: groups.offline)
            }
        // Equal counts tell no one: presence changes often, and seldom how many there are.
        let people = kind == .loading ? nil : groups.count
        let online = kind == .grouped ? groups.online.count : nil
        if count != people { count = people }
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
