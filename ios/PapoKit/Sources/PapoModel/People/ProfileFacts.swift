//! What someone's profile has to show: only what they really wrote, and what the server knows of
//! them. Which words and dates it becomes is the screen's.

public import Foundation
public import PapoFFI

extension FfiProfileItem {
    /// What they wrote about themselves, or nil.
    public var about: String? { description?.statement }

    /// When the account was made. Nil when the server does not say, or in a way nobody can read.
    public var joined: Date? {
        // The parser takes no more than three digits of a second's parts, and the server writes six.
        memberSince.flatMap { text in
            try? Date(text.replacing(/\.\d+/, with: ""), strategy: .iso8601)
        }
    }
}

extension FfiListedMember {
    /// The words they wrote beside their presence, or nil.
    public var status: String? { statusMessage?.statement }
}

extension FfiMemberItem {
    /// The roles that can be shown, in the server's order.
    public var namedRoles: [FfiRoleLabel] { roles.filter { $0.name?.statement != nil } }
}

/// The words beside someone's presence: as everybody hears them while the person is there, and as
/// they were read with the profile otherwise. Those may have been taken back since.
public func shownStatus(heard: FfiListedMember?, read: FfiProfileItem?) -> String? {
    switch heard?.presence {
    case .available, .away, .busy: heard?.status
    case .offline, .unknown, nil: read?.statusMessage?.statement
    }
}

extension String {
    /// Nil when it says nothing.
    fileprivate var statement: String? {
        let words = trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }
}
