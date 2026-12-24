//! What a person types to sign in or to create an account, held to what servers take. Whether it
//! is right is the server's to say.

import Foundation
import PapoFFI

public struct AccountEntry: Equatable, Sendable {
    public enum Field: Hashable, Sendable {
        case username, password
    }

    public var username: String
    public var password = ""
    /// Whether the account is still to be created, which asks more of both fields.
    public var isNew: Bool

    public init(username: String = "", isNew: Bool = false) {
        self.username = username
        self.isNew = isNew
    }

    /// The username as it is sent.
    public var trimmedUsername: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the password would do for a new account.
    public var meetsPasswordRule: Bool { newPasswordRulesMet(password: password) }

    /// The first field that does not hold enough yet; nil when the entry can be sent.
    public var incomplete: Field? {
        let shortestUsername = isNew ? 3 : 1
        if trimmedUsername.unicodeScalars.count < shortestUsername { return .username }
        let isPasswordEnough = isNew ? meetsPasswordRule : !password.isEmpty
        return isPasswordEnough ? nil : .password
    }

    /// Cuts both fields to what a server takes.
    public mutating func keepToLimits() {
        username = username.limited(to: .username)
        password = password.limited(to: .password)
    }
}
