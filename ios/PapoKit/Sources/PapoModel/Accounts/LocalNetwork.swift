//! Which servers are on this device or on the network it is in, as far as their address tells.
//! iOS asks the person before an app may reach the network, and refuses without a word later on:
//! such a server then looks like one that does not answer.

import Foundation
import PapoFFI

/// The host in a server's canonical address.
struct ServerHost {
    let name: String

    init(address: String) {
        name = URLComponents(string: address)?.host ?? ""
    }

    var isThisDevice: Bool {
        name == "localhost" || name == "[::1]" || ipv4?.first == 127
    }

    /// A private address or a `.local` name. Other names can lead there too; nothing says so.
    var isOnLocalNetwork: Bool {
        if name.hasSuffix(".local") { return true }
        guard let ipv4 else { return false }
        return switch (ipv4[0], ipv4[1]) {
        case (10, _), (172, 16...31), (192, 168), (169, 254): true
        default: false
        }
    }

    /// The four numbers of an address; nil for a name.
    private var ipv4: [UInt8]? {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { UInt8($0) }
        return parts.count == 4 && numbers.count == 4 ? numbers : nil
    }
}

extension SignIn {
    /// Whether the last attempt got no answer from a server that iOS may be keeping from the app.
    public var mayLackLocalNetwork: Bool {
        problem == .noAnswer && ServerHost(address: server.address).isOnLocalNetwork
    }
}
