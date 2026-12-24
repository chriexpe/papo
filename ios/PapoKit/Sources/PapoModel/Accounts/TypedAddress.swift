//! The address of a server as a person types it: what is wrong with it and whether it is safe,
//! before anything is sent. Which addresses are valid is the SDK's to say.

public import PapoFFI

public struct TypedAddress: Equatable, Sendable {
    /// Why the SDK does not take an address.
    public enum Problem: Equatable, Sendable {
        /// Neither `http` nor `https`.
        case scheme
        /// A username or a password in front of the host.
        case userinfo
        case query
        case fragment
        case malformed
    }

    /// The address as the SDK would save it; nil while nothing or nothing valid is typed.
    let server: FfiServerAddress?
    /// Nil also while nothing is typed.
    public let problem: Problem?

    /// Without a scheme in `typed`, `https` is meant.
    public init(_ typed: String) {
        let address = FfiClient.address(typed: typed)
        server = try? canonicalServerAddress(address: address)
        let isEmpty = typed.allSatisfy(\.isWhitespace)
        problem = server == nil && !isEmpty ? Problem(rejected: address) : nil
    }

    var isEmpty: Bool { server == nil && problem == nil }

    /// Whether what is sent there can be read on the way: plain HTTP to more than this device or
    /// the network it is in.
    public var isUnencrypted: Bool {
        guard let server, server.canonical.hasPrefix("http://") else { return false }
        let host = ServerHost(address: server.canonical)
        return !host.isThisDevice && !host.isOnLocalNetwork
    }
}

extension TypedAddress.Problem {
    /// The SDK says only that it rejects `address`. What it never allows is easy to see.
    fileprivate init(rejected address: String) {
        let parts = address.split(separator: "://", maxSplits: 1, omittingEmptySubsequences: false)
        let scheme = parts[0].lowercased()
        let rest = parts.count > 1 ? parts[1] : ""
        let host = rest.prefix { !"/?#".contains($0) }
        let beforeFragment = rest.prefix { $0 != "#" }
        self =
            if scheme != "http" && scheme != "https" {
                .scheme
            } else if host.contains("@") {
                .userinfo
            } else if beforeFragment.contains("?") {
                .query
            } else if beforeFragment.endIndex < rest.endIndex {
                .fragment
            } else {
                .malformed
            }
    }
}
