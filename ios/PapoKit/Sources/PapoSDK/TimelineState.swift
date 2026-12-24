//! What one conversation window shows: the SDK's rows and the stamp that belongs to them.
//! It never sorts, resolves gaps, pages or reports reading. Whoever opened the window releases it.

public import Observation
public import PapoFFI

/// The rows of one open window. Make a fresh one for every window: a state that was closed ignores
/// what still arrives for it.
@MainActor
@Observable
public final class TimelineState {
    /// The window's rows, oldest first.
    public private(set) var rows: [FfiTimelineItem] = []

    /// Proof of which rows are shown, for reporting them as read. Always the one that came with
    /// `rows`; nil while there are none to report.
    public private(set) var stamp: FfiTimelineStamp?

    /// Why the SDK ended the window, once it did.
    public private(set) var closedReason: FfiHistoryClosedReason?

    /// Whether the window was closed here, by its owner.
    public private(set) var isClosed = false

    public init() {}

    /// Shows the window's rows and follows its changes until it ends or the task is cancelled.
    ///
    /// Throws when the window was released or can no longer be read, and when a change does not fit
    /// the rows. A new call starts again from the window's current rows.
    public func follow(_ timeline: FfiTimeline) async throws {
        let subscription = try timeline.subscribe()
        show(subscription.snapshot())
        try await PapoSDK.follow(subscription) { event in
            try self.apply(event)
        }
    }

    /// Clears the window and ignores what still arrives. An unfinished reading report stays valid.
    public func close() {
        rows = []
        stamp = nil
        isClosed = true
    }

    private func show(_ snapshot: FfiTimelineSnapshot) {
        guard !isClosed else { return }
        rows = snapshot.items
        stamp = snapshot.stamp
        closedReason = nil
    }

    private func apply(_ event: FfiTimelineEvent) throws {
        guard !isClosed else { return }
        switch event {
        case .update(let newStamp, let diffs):
            try rows.apply(diffs.map(\.listEdit))
            stamp = newStamp
        case .closed(let reason):
            rows = []
            stamp = nil
            closedReason = reason
        }
    }
}
