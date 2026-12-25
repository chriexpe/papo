//! A link that sets a new password, as the owner of a server hands it out: which texts are one, and
//! what is in it. Whether it still works is the server's to say.

import Foundation
import PapoFFI

/// Whoever has the token can take the account over, so nothing that prints this shows it.
public struct RecoveryLink: Equatable, Sendable {
    let token: String
    /// The server that the link names, if it names one. Anybody can write a link: this may only keep
    /// the token from going to another server, and never decides where it goes.
    let server: FfiServerAddress?

    private static let mostTokenBytes = 256

    /// Takes the address that every Papo server gives out,
    /// `https://papo.cyberasilo.online/passwordchange/<token>`, and the one that opens the app,
    /// `papo-reset://passwordchange/<token>`, both with the server as `?server=` or without. Nil for
    /// everything else.
    public init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let link = URLComponents(string: trimmed),
            let token = Self.token(in: link), Self.isToken(token),
            let named = Self.servers(namedBy: link)
        else { return nil }
        self.token = token
        server = named.first
    }

    private static func token(in link: URLComponents) -> String? {
        guard link.user == nil, link.password == nil, link.fragment == nil else { return nil }
        let path: String
        switch (link.scheme?.lowercased(), link.host?.lowercased(), link.port) {
        case ("https", "papo.cyberasilo.online", nil), ("https", "papo.cyberasilo.online", 443):
            guard link.percentEncodedPath.hasPrefix("/passwordchange/") else { return nil }
            path = String(link.percentEncodedPath.dropFirst("/passwordchange/".count))
        case ("papo-reset", "passwordchange", nil):
            path = String(link.percentEncodedPath.dropFirst())
        default: return nil
        }
        return path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    private static func isToken(_ text: String) -> Bool {
        (1...mostTokenBytes).contains(text.utf8.count)
            && text.utf8.allSatisfy { byte in
                switch UInt8(byte) {
                case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                    UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
                    true
                default: false
                }
            }
    }

    /// At most one. Nil when the link names several, or one that is no address.
    private static func servers(namedBy link: URLComponents) -> [FfiServerAddress]? {
        let named = (link.queryItems ?? []).filter { $0.name == "server" }
        guard named.count <= 1 else { return nil }
        let servers = named.compactMap { item in
            try? canonicalServerAddress(address: FfiClient.address(typed: item.value ?? ""))
        }
        return servers.count == named.count ? servers : nil
    }
}

extension RecoveryLink: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "RecoveryLink" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
