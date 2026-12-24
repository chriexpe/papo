//! What identifies a timeline row while rows around it come and go. Never its position.

public import PapoFFI

/// A row's identity within one window.
public enum TimelineRowID: Hashable, Sendable {
    /// A message, by its server ID.
    case message(String)
    /// A message written here that the server has not shown yet, by its local ID.
    case unsent(String)
    /// The day heading before a message.
    case day(before: String)
    case unread
    case gap(FfiHistoryGap)
    case loading(FfiTimelineDirection)
    /// A kind of row that this version of the app does not know.
    case unknown

    /// Whether the row is a message the server has, which can be reported as seen.
    public var isMessage: Bool {
        if case .message = self { true } else { false }
    }
}

extension FfiTimelineItem {
    public var rowID: TimelineRowID {
        switch self {
        case .message(let id, _, _, _, _): .message(id)
        case .localEcho(let id, _, _): .unsent(id)
        case .date(_, let beforeMessageId): .day(before: beforeMessageId)
        case .unread: .unread
        case .gap(let gap): .gap(gap)
        case .loading(let direction): .loading(direction)
        case .unsupported: .unknown
        }
    }
}
