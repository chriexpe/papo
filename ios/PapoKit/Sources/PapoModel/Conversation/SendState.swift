//! How far a message that was written here has come, as its row says it. What the person can do
//! about one that did not go is in `UnsentMessages.swift`.

public enum SendState: Equatable, Sendable {
    /// Safe on this device, for when there is a connection.
    case queued
    case sending
    case refused
    /// It may have arrived: nobody answered.
    case unconfirmed

    /// Whether it waits for the person to do something about it.
    public var needsDecision: Bool { self == .refused || self == .unconfirmed }
}

extension MessageRow {
    /// Whether the row is this device's own message and not yet the server's, which may have it.
    var isUnsent: Bool {
        if case .message? = pending?.kind { true } else { false }
    }

    /// Nil for a message that the server has, also while an edit or its deletion is on its way.
    public var sendState: SendState? {
        guard let pending, case .message = pending.kind else { return nil }
        return switch pending.state {
        case .preparing, .queued: .queued
        case .sending: .sending
        case .failed: .refused
        case .unknown: .unconfirmed
        case .sent, .unsupported: nil
        }
    }
}
