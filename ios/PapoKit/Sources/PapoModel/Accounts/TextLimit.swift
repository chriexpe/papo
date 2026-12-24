//! The longest texts that a server takes from someone who signs in or sets it up.

/// A length in Unicode scalars, which is what servers count.
public enum TextLimit: Int, Sendable {
    case username = 16
    case password = 64
    case serverName = 32
}

extension String {
    /// The text without what is too much.
    public func limited(to limit: TextLimit) -> String {
        String(unicodeScalars.prefix(limit.rawValue))
    }
}
