//! Who a session's people are: the names, colours and roles that rows show for an ID. Rows look
//! them up when drawn, so a name that arrives or changes later reaches rows already on screen.

public import Observation
public import PapoFFI

/// The people of one exact session, banned ones included, since their messages still name them.
/// Another session gets a fresh object.
@MainActor
@Observable
public final class People {
    /// In the SDK's order.
    public private(set) var members: [FfiMemberItem] = [] {
        didSet {
            byId = Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            idsByUsername = nil
        }
    }

    private var byId: [String: FfiMemberItem] = [:]
    /// Nil until somebody asks: few pages do, and the people of a server change often.
    @ObservationIgnored private var idsByUsername: [String: String]?

    public init() {}

    /// Nil when the server has no such person, or the SDK does not know them yet.
    public subscript(userId: String) -> FfiMemberItem? { byId[userId] }

    /// Nil when the server has nobody with this username, or the SDK does not know them yet.
    public func member(ofUsername username: String) -> FfiMemberItem? {
        // What was looked up before says nothing about later people.
        let members = members
        let ids =
            idsByUsername
            ?? Dictionary(
                members.compactMap { member in member.username.map { ($0, member.id) } },
                uniquingKeysWith: { first, _ in first })
        idsByUsername = ids
        return ids[username].flatMap { byId[$0] }
    }

    /// The name to show for a person, or nil when there is none to show.
    public func name(of userId: String) -> String? {
        self[userId].flatMap { displayName(nickname: $0.nickname, username: $0.username) }
    }

    /// Follows the session's people until it ends or the task is cancelled. A new call starts
    /// again from the current ones.
    public func follow(_ session: FfiSession) async throws {
        let subscription = session.observeMembers()
        members = subscription.snapshot().items
        try await PapoModel.follow(subscription) { update in
            try self.members.apply(update.diffs.map(\.listEdit))
        }
    }
}
