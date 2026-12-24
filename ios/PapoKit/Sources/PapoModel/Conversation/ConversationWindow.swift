//! One open window on a conversation: its rows, the history around them and what the reader saw.
//! The screen says which rows show; this asks the SDK for more history and reports reading.

public import Observation
public import PapoFFI

/// A window that `FfiSession.withConversation` opened and will release. Going somewhere else in
/// the conversation is another window; a released one keeps showing its last rows.
@MainActor
@Observable
public final class ConversationWindow {
    public let timeline = TimelineState()

    /// Which history is loading, failed or exhausted.
    public private(set) var history: HistoryPaging

    /// The catch-up block and the messages that arrived meanwhile; nil until read.
    public private(set) var reading: FfiTimelineReadingState?

    /// Whether new messages arrive in this window. One opened further back does not reach them.
    public let isLive: Bool

    /// The saved place this window opened at, to scroll to; nil when it opened at the newest
    /// message or at an exact one.
    public let anchor: FfiReadingPosition?

    @ObservationIgnored private let window: FfiTimeline
    @ObservationIgnored private let session: FfiSession
    @ObservationIgnored private var visible: Set<TimelineRowID> = []
    @ObservationIgnored private var seen: (messageIds: [String], image: TimelineImage)?
    @ObservationIgnored private var reports = ReadingReports()

    init(
        _ window: FfiTimeline, of session: FfiSession, isLive: Bool, anchor: FfiReadingPosition?
    ) {
        self.window = window
        self.session = session
        self.isLive = isLive
        self.anchor = anchor
        history = HistoryPaging(isLive: isLive)
    }

    /// Whether a window that is not live was read up to the newest message. Open a live one then:
    /// this one does not follow what comes next.
    public var reachedNewest: Bool {
        !isLive && history.newer == .exhausted
    }

    /// Follows the window until it ends or the task is cancelled. Throws what the SDK threw.
    public func follow() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.followRows() }
            group.addTask { try await self.followReading() }
            try await group.waitForAll()
        }
    }

    /// The screen drew `image` and shows these rows of it.
    ///
    /// `seen` are the messages shown well enough to count as read, top to bottom. Leave it empty
    /// while something covers them or the app is not in front, and call `readingInterrupted`.
    public func rowsShown(
        _ rows: [TimelineRowID], seen messageIds: [String], in image: TimelineImage
    ) {
        visible = Set(rows)
        seen = (messageIds, image)
        askForHistory()
        reportSeen()
    }

    /// The reader stopped looking or is about to jump: messages between the last ones seen and
    /// the next were skipped, not read.
    public func readingInterrupted() {
        seen = nil
        reports.jumped()
    }

    /// Fills a gap that failed, at once when it is near the visible rows.
    public func retry(_ gap: FfiHistoryGap) {
        history.retry(gap)
        askForHistory()
    }

    private func followRows() async throws {
        try await timeline.follow(window, of: session, changed: askForHistory)
    }

    private func followReading() async throws {
        let subscription = try window.subscribeReading()
        reading = subscription.snapshot()
        try await PapoModel.follow(subscription) { event in
            // Why a window closed comes with its rows.
            if case .update(let state) = event {
                self.reading = state
            }
        }
    }

    private func askForHistory() {
        guard let rows = timeline.image?.rows else { return }
        for request in history.due(rows: rows.lazy.map(\.id), visible: visible) {
            Task { await send(request) }
        }
    }

    private func send(_ request: HistoryRequest) async {
        let page: FfiTimelinePage?
        do {
            switch request {
            case .page(let direction): page = try await window.paginate(direction: direction)
            case .gap(let gap): page = try await window.fillGap(gap: gap)
            }
        } catch {
            page = nil
        }
        history.answered(request, page: page)
        // The rows on screen may call for more without the reader moving.
        if page != nil {
            askForHistory()
        }
    }

    private func reportSeen() {
        guard let seen,
            let report = reports.due(seen: seen.messageIds, revision: seen.image.revision)
        else { return }
        Task { await send(report, stamp: seen.image.stamp) }
    }

    private func send(_ report: ReadingReports.Report, stamp: FfiTimelineStamp) async {
        let answer: ReadingReports.Answer
        do {
            try await window.reportVisible(
                stamp: stamp,
                messageIds: report.messageIds,
                continuity: report.isJump ? .discontinuous : .continuous)
            answer = .accepted
        } catch FfiTimelineError.StaleSnapshot {
            answer = .stale
        } catch {
            answer = .failed
        }
        reports.answered(report, answer)
        reportSeen()
    }
}
