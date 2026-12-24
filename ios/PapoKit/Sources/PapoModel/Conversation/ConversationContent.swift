//! What a conversation shows: its messages, or why there are none.

public import PapoFFI

public enum ConversationContent: Equatable, Sendable {
    case opening
    case messages
    /// Nobody wrote here yet.
    case empty
    /// It never showed since it was opened, and there is no connection.
    case unreachable
    /// It did not open for a reason that may pass.
    case failed
    /// The server closed it for this account.
    case closed(FfiHistoryClosedReason)
}

extension FfiHistoryClosedReason {
    /// Whether opening the conversation again could work.
    public var mayPass: Bool {
        switch self {
        case .channelRemoved, .channelDeleted, .notFound: false
        case .accountClosed, .forbidden, .permissionDenied, .other: true
        }
    }
}

extension Error {
    /// Why the SDK refuses to open or follow a conversation; nil when it failed for another reason.
    var closedReason: FfiHistoryClosedReason? {
        switch self as? FfiTimelineError {
        case .Closed(let reason), .History(.closed(let reason)): reason
        default: nil
        }
    }
}
