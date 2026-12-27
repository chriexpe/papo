//! The longest texts that a server takes from a person.

/// A length in Unicode scalars, which is what servers count.
public enum TextLimit: Sendable {
    case username, password, serverName, roleName
    case channelName, channelTopic
    case displayName, statusMessage, about, typingPhrase

    /// How many a server takes at most.
    public var most: Int {
        switch self {
        case .username: 16
        case .password: 64
        case .serverName, .roleName, .channelName: 32
        case .channelTopic: 512
        case .displayName: 32
        case .statusMessage: 64
        case .about: 512
        case .typingPhrase: 64
        }
    }
}

extension String {
    /// The text without what is too much.
    public func limited(to limit: TextLimit) -> String {
        String(unicodeScalars.prefix(limit.most))
    }
}
