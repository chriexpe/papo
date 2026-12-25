//! What a conversation shows: its messages, or why there are none.

public import PapoFFI

public enum ConversationContent: Equatable, Sendable {
    case opening
    case messages
    /// Nobody wrote here yet.
    case empty
    /// There is no connection, and nothing to show without one.
    case unreachable
    /// It did not open for a reason that may pass.
    case failed
    /// The server closed it for this account.
    case closed(FfiHistoryClosedReason)
}

extension ConversationContent {
    /// `window` is the one on screen, nil until the first one has rows, and `failure` why it does not
    /// come. The rest is as `ConversationVisit.content` says.
    @MainActor init(
        of window: ConversationWindow?, failure: (any Error)?, during trouble: ConnectionTrouble?,
        isListed: Bool
    ) {
        if let window {
            if let reason = window.timeline.closedReason {
                self = .closed(reason)
                return
            }
            if window.timeline.image?.isEmpty != true {
                self = .messages
                return
            }
            if window.isKnownEmpty {
                self = .empty
                return
            }
        } else if let reason = failure?.closedReason ?? (isListed ? nil : .notFound) {
            self = .closed(reason)
            return
        }
        if trouble == .offline {
            self = .unreachable
        } else {
            self = failure == nil ? .opening : .failed
        }
    }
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
