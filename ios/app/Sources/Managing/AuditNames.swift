//! What the sentences of the audit log call people, channels and roles: as the server calls them now,
//! or as it wrote them down.

import PapoFFI
import PapoModel

struct AuditNames {
    private let account: OpenAccount

    init(_ account: OpenAccount) { self.account = account }

    /// The log keeps only the username of who did something.
    func name(ofUsername username: String) -> String {
        account.people.member(ofUsername: username).flatMap(Self.name) ?? username
    }

    /// Nil for somebody who is not on the server any more.
    func person(_ id: String) -> (name: String, username: String)? {
        guard let member = account.people[id], let username = member.username else { return nil }
        return (Self.name(of: member) ?? username, username)
    }

    func channel(_ id: String) -> String? { account.channelName(ofId: id) }

    func role(_ id: String) -> String? { account.roles[id]?.label.name }

    private static func name(of member: FfiMemberItem) -> String? {
        displayName(nickname: member.nickname, username: member.username)
    }
}
