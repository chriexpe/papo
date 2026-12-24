//! What a window tells the SDK the reader has seen, and when. Desktop's rules: one report on its
//! way at a time; a refused one goes again from newer rows, a failed one waits for other rows.
//! Whether the reader can see the rows at all is the screen's to say.

import PapoFFI

/// The messages last reported by one window, and what the next report says.
struct ReadingReports {
    struct Report: Equatable {
        /// The image the messages were seen in.
        let revision: Int
        let messageIds: [String]
        /// The reader got here by a jump, not by scrolling: what lies between was skipped.
        let isJump: Bool
    }

    enum Answer {
        case accepted
        /// Refused because the SDK has replaced those rows since, or the connection they came by.
        case stale
        case failed
    }

    /// The messages last reported, or on their way.
    private var sent: [String] = []
    private var isInFlight = false
    /// A new window opened somewhere, which is a jump there.
    private var hasJumped = true
    /// The image a report was refused for. None goes again until there is another.
    private var staleRevision: Int?

    /// The next report is a jump.
    mutating func jumped() {
        hasJumped = true
    }

    /// The report that these messages call for, if any. It counts as sent.
    mutating func due(seen messageIds: [String], revision: Int) -> Report? {
        guard !isInFlight, !messageIds.isEmpty, messageIds != sent, revision != staleRevision
        else { return nil }
        let report = Report(revision: revision, messageIds: messageIds, isJump: hasJumped)
        hasJumped = false
        staleRevision = nil
        isInFlight = true
        sent = messageIds
        return report
    }

    /// Records what came back. A report that did not arrive leaves the next one a jump if it was.
    mutating func answered(_ report: Report, _ answer: Answer) {
        isInFlight = false
        switch answer {
        case .accepted:
            return
        case .stale:
            sent = []
            staleRevision = report.revision
        case .failed:
            break
        }
        hasJumped = hasJumped || report.isJump
    }
}

extension Error {
    /// Whether the SDK refused something because it has other rows than the ones it was about.
    /// Another image always follows. The window says so when it knows them already, the history
    /// below it when it published them a moment ago. A new connection brings other rows too, and
    /// ends the reports that were on their way.
    var isStaleImage: Bool {
        switch self as? FfiTimelineError {
        case .StaleSnapshot, .History(.staleSnapshot), .Reading(.History(.staleSnapshot)): true
        case .Reading(.History(.session(.Superseded))), .Reading(.Failure(.Superseded)): true
        default: false
        }
    }
}
