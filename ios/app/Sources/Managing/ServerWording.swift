//! How the changes of a server and its access are put into words.

import PapoModel
import SwiftUI

/// Who may join a server.
enum ServerAccess: CaseIterable {
    case open, closed

    init(isPublic: Bool) { self = isPublic ? .open : .closed }

    var name: String {
        switch self {
        case .open: String(localized: "Public")
        case .closed: String(localized: "Private")
        }
    }

    var line: String {
        switch self {
        case .open: String(localized: "Anyone with the address can make an account")
        case .closed: String(localized: "New accounts need the server password")
        }
    }
}

extension ServerChange: SavableChange {
    func carryOut(for account: OpenAccount) async throws {
        try await account.management.carryOut(self)
    }

    var problem: LocalizedStringResource {
        switch self {
        case .name: "Couldn’t save the server’s name."
        case .picture: "Couldn’t save the server’s picture."
        case .open: "Couldn’t make the server public."
        case .closed: "Couldn’t save the server password."
        }
    }

    func farewell(for account: OpenAccount) -> LocalizedStringResource? {
        guard account.management.hasEndedSession else { return nil }
        // In full, because Xcode 26 does not list the second text otherwise.
        return switch self {
        case .closed: LocalizedStringResource("Server password saved. Sign in again.")
        case .open: LocalizedStringResource("The server is public now. Sign in again.")
        case .name, .picture: nil
        }
    }
}
