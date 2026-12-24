//! What keeps an open account from hearing its server, as Chats tells it.

public import PapoFFI

public enum ConnectionTrouble: Equatable, Sendable {
    /// The SDK is asking the server now.
    case reconnecting
    /// The last try failed. What is saved here can be read, and the SDK tries again later.
    case offline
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
