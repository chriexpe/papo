//! What a saved server looks like wherever it is listed: its name, its people and its picture, as
//! the account that it shows knows them.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerFace {
    let server: FfiSavedServer
    /// Nil while the account restores and when nobody is signed in. The SDK then tells no more of
    /// the server than its address.
    let account: OpenAccount?

    var name: String { toldName ?? server.shortAddress }

    /// How many people there are and how many of them are online, as far as it is known.
    var people: String? {
        guard let facts = account?.facts, let people = facts.peopleCount else { return nil }
        let everyone = String(localized: "\(people) people")
        guard let online = facts.onlineCount else { return everyone }
        return String(localized: "\(online) online") + " · " + everyone
    }

    /// The line under the name in a list. The address, when the name is not the address already.
    var line: String {
        people ?? (toldName == nil ? "" : server.shortAddress)
    }

    func tile(size: CGFloat) -> Tile {
        Tile(
            name: name, size: size,
            picture: account?.facts.server?.iconFormat == nil ? nil : .serverIcon, account: account)
    }

    private var toldName: String? {
        account?.facts.server?.name.flatMap { $0.isEmpty ? nil : $0 }
    }
}

extension AppModel {
    func face(of server: FfiSavedServer) -> ServerFace {
        let account = accounts.activeAccount(of: server.id)
        return ServerFace(server: server, account: account.flatMap { open[$0.id] })
    }

    /// The server that an account is on. Nil when it is not saved any more.
    func face(of account: FfiAccountId) -> ServerFace? {
        accounts.servers.first { $0.id == account.serverId }.map(face(of:))
    }

    /// Nil when the server is not saved any more.
    func serverName(of account: FfiAccountId) -> String? { face(of: account)?.name }

    /// Whether a list of every account has to say which server something is on.
    var hasSeveralServers: Bool { accounts.servers.count > 1 }

    /// What tells somebody apart from others of the same name. Whose server it is needs saying only
    /// when there is another one.
    func handle(of username: String?, on account: FfiAccountId) -> String {
        let server = hasSeveralServers ? serverName(of: account) : nil
        return [username.map { "@\($0)" }, server].compactMap(\.self).joined(separator: " · ")
    }
}
