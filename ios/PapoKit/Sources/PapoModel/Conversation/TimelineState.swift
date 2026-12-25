//! What one conversation window holds: the SDK's rows, ready to draw, and the stamp that belongs
//! to them. It never sorts, pages or reports reading; see `ConversationWindow`.

public import Observation
public import PapoFFI

/// The rows the SDK published together, with its proof of them.
///
/// Whoever draws the rows keeps the whole image, because a list may draw one a little later than
/// it arrives and must then report what it showed of the one it drew.
public struct TimelineImage: Sendable {
    /// Oldest first.
    public let rows: [TimelineRow]

    /// Proves to the SDK which rows were shown, when they are reported as seen.
    let stamp: FfiTimelineStamp

    /// Counts the images of one window, so that two can be told apart.
    public let revision: Int

    /// Whether it has nothing to show: no row, or only the one that says a page is loading.
    var isEmpty: Bool {
        rows.allSatisfy { row in if case .loading = row.id { true } else { false } }
    }
}

/// The newest image of one window. Make a fresh one for every window.
@MainActor
@Observable
public final class TimelineState {
    /// Nil before the window was read and after it ended.
    public private(set) var image: TimelineImage?

    /// Why the SDK ended the window, once it did.
    public private(set) var closedReason: FfiHistoryClosedReason?

    public init() {}

    /// Shows the window's rows and follows its changes until it ends or the task is cancelled.
    ///
    /// Throws when the window was released or can no longer be read, and when a change does not fit
    /// the rows. A new call starts again from the window's current rows, or says why it closed.
    public func follow(_ timeline: FfiTimeline, of session: FfiSession) async throws {
        let reader = TimelineRowReader(session)
        let subscription: FfiTimelineSubscription
        do {
            subscription = try timeline.subscribe()
        } catch {
            guard let reason = error.closedReason else { throw error }
            return close(reason)
        }
        let snapshot = subscription.snapshot()
        let rows = await reader.rows(snapshot.items)
        // Once cancelled, these rows may belong to another call already.
        guard !Task.isCancelled else { return }
        publish(rows, stamp: snapshot.stamp)
        try await PapoModel.follow(subscription) { event in
            try await self.apply(event, reader)
        }
    }

    private func apply(_ event: FfiTimelineEvent, _ reader: TimelineRowReader) async throws {
        switch event {
        case .update(let stamp, let diffs):
            let edits = await reader.edits(diffs)
            guard !Task.isCancelled else { return }
            var rows = image?.rows ?? []
            try rows.apply(edits)
            publish(rows, stamp: stamp)
        case .closed(let reason):
            close(reason)
        }
    }

    private func close(_ reason: FfiHistoryClosedReason) {
        image = nil
        closedReason = reason
    }

    private func publish(_ rows: [TimelineRow], stamp: FfiTimelineStamp) {
        image = TimelineImage(rows: rows, stamp: stamp, revision: (image?.revision ?? 0) + 1)
    }
}
