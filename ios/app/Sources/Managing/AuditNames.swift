//! What the sentences of the audit log call people, channels and roles: as the server calls them now,
//! or as it wrote them down.

import PapoFFI
import PapoModel

struct AuditNames {
    private let people: [String: FfiMemberItem]
    private let usernames: [String: FfiMemberItem]
    private let channels: [String: FfiChannelItem]
    private let roles: [String: String]

    init(_ account: OpenAccount) {
        let members = account.people.members
        people = Dictionary(members.map { ($0.id, $0) }) { first, _ in first }
        usernames = Dictionary(
            members.compactMap { member in member.username.map { ($0, member) } }
        ) { first, _ in first }
        channels = Dictionary(account.channels.channels.map { ($0.id, $0) }) { first, _ in first }
        // Also those that nobody has.
        let known = account.session.observeRoles().snapshot().items
        roles = Dictionary(
            known.compactMap { role in role.name.map { (role.id, $0) } }
        ) { first, _ in first }
    }

    /// The log keeps only the username of who did something.
    func name(ofUsername username: String) -> String {
        usernames[username].flatMap(Self.name) ?? username
    }

    /// Nil for somebody who is not on the server any more.
    func person(_ id: String) -> (name: String, username: String)? {
        guard let member = people[id], let username = member.username else { return nil }
        return (Self.name(of: member) ?? username, username)
    }

    func channel(_ id: String) -> String? { channels[id]?.markedName }

    func role(_ id: String) -> String? { roles[id] }

    private static func name(of member: FfiMemberItem) -> String? {
        displayName(nickname: member.nickname, username: member.username)
    }
}
