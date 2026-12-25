//! What keeps an open account from hearing its server, as the places tell it.

public import PapoFFI

public enum ConnectionTrouble: Equatable, Sendable {
    /// The SDK is asking the server now.
    case reconnecting
    /// The last try failed. What is saved here can be read, and the SDK tries again later.
    case offline

    /// What accounts whose rows stand in one list have in common. Nil as soon as one of them hears
    /// its server: the list changes then, and what the others have saved can still be read.
    public static func shared(by connections: [FfiConnectionState]) -> ConnectionTrouble? {
        let troubles = connections.compactMap(\.trouble)
        guard troubles.count == connections.count else { return nil }
        return troubles.contains(.reconnecting) ? .reconnecting : troubles.first
    }
}

extension FfiConnectionState {
    /// Nil when there is none.
    public var trouble: ConnectionTrouble? {
        switch self {
        case .online: nil
        case .connecting: .reconnecting
        case .backoff, .offline, .unsupported: .offline
        }
    }
}
