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

    /// Which history is loading, failed or exhausted. Changes only when one of those does.
    public private(set) var history: HistoryProgress

    /// The catch-up block and the messages that arrived meanwhile; nil until read.
    public private(set) var reading: FfiTimelineReadingState?

    /// Where the messages the reader skipped are from what is on screen; nil when none are left.
    public private(set) var catchUp: CatchUpMarks?

    /// Whether the server said that nobody wrote here yet. A window that opened without a
    /// connection has no messages either, only because none are saved here.
    private(set) var isKnownEmpty = false

    /// Which connection there is; nil without one.
    private var connection: UInt64?

    /// The account's changes of messages that failed, for `dropChangesOfDeletedMessages`.
    var failedChanges: [FfiOperation] = []

    /// Whether new messages arrive in this window. One opened further back does not reach them.
    public let isLive: Bool

    /// The saved place this window opened at, to scroll to; nil when it opened at the newest
    /// message or at an exact one.
    public let anchor: FfiReadingPosition?

    @ObservationIgnored private let window: FfiTimeline
    @ObservationIgnored let session: FfiSession
    @ObservationIgnored private var paging: HistoryPaging
    @ObservationIgnored private var reports = ReadingReports()
    /// What the screen drew last, and the messages of it that count as seen.
    @ObservationIgnored private var drawn: (rows: Range<Int>, image: TimelineImage)?
    @ObservationIgnored private var seen: [String] = []

    init(
        _ window: FfiTimeline, of session: FfiSession, isLive: Bool, anchor: FfiReadingPosition?
    ) {
        self.window = window
        self.session = session
        self.isLive = isLive
        self.anchor = anchor
        paging = HistoryPaging(isLive: isLive)
        history = paging.progress
    }

    /// Whether a window that is not live was read up to the newest message. Open a live one then:
    /// this one does not follow what comes next.
    public var reachedNewest: Bool {
        !isLive && history.newer == .exhausted
    }

    /// Whether it can take the place of another window without anything missing for a moment.
    var isReady: Bool {
        timeline.closedReason != nil || (timeline.image != nil && reading != nil)
    }

    func has(_ place: ListPlace) -> Bool {
        guard case .message(let messageId) = place else { return true }
        return timeline.image?.rows.contains { $0.id == .message(messageId) } == true
    }

    /// Follows the window until it ends or the task is cancelled. Throws what the SDK threw.
    public func follow() async throws {
        try await withThrowingTaskGroup(of: Bool.self) { group in
            group.addTask {
                try await self.timeline.follow(self.window, of: self.session)
                return true
            }
            group.addTask {
                try await self.followReading()
                return false
            }
            group.addTask {
                try await self.followConnection()
                return false
            }
            group.addTask {
                await self.askWhenEmpty()
                return false
            }
            group.addTask {
                // The conversation can be read without this.
                try? await self.dropChangesOfDeletedMessages()
                return false
            }
            // The window ends with its rows, which also say why.
            for try await isTheEnd in group where isTheEnd {
                group.cancelAll()
            }
        }
    }

    /// The screen drew `image` and shows these rows of it, counted from the oldest.
    ///
    /// Call it for every image that is drawn, also when it shows the same rows as the one before,
    /// and whenever other rows show. What the SDK refused for an older image goes again only then.
    ///
    /// `seen` are those of its messages that show well enough to count as read, top to bottom; the
    /// unsent ones among them do not matter. Leave it empty while something covers them or the app
    /// is not in front, and call `readingInterrupted`.
    public func rowsShown(_ rows: Range<Int>, seen messageIds: [String], of image: TimelineImage) {
        drawn = (rows, image)
        // The SDK refuses a whole report for one ID that the server does not have.
        let shown = image.rows[rows.clamped(to: image.rows.indices)]
        seen = messageIds.filter { id in shown.contains { $0.id == .message(id) } }
        askForHistory()
        markCatchUp()
        reportSeen()
    }

    /// The reader stopped looking or is about to jump: messages between the last ones seen and
    /// the next were skipped, not read.
    public func readingInterrupted() {
        seen = []
        reports.jumped()
    }

    /// Where the button at the bottom leads; nil when it has nothing to do. See `WayDown`.
    public func wayDown(atNewest: Bool, sawFirstNew: Bool) -> WayDown? {
        WayDown(reading, atNewest: atNewest && isLive, sawFirstNew: sawFirstNew)
    }

    /// The oldest message the reader skipped, when this window holds it: scroll to it. Otherwise
    /// `findOldestSkipped` says where to open another window.
    public var oldestSkipped: String? {
        guard let block = reading?.catchUp, !block.needsHistory, let id = block.startTargetId,
            timeline.image?.rows.contains(where: { $0.id == .message(id) }) == true
        else { return nil }
        return id
    }

    /// Loads the history that is missing before the oldest skipped message and says where that is.
    /// Nil when nothing is skipped any more. Cancelling the task stops the loading.
    ///
    /// Keep this window open meanwhile. A second call at once loads the same again.
    public func findOldestSkipped() async throws -> ConversationPlace? {
        guard reading?.catchUp != nil else { return nil }
        do {
            return try await seekOldestSkipped()
        } catch FfiTimelineError.FocusMissing {
            // Perhaps it was all read meanwhile. `reading` may hear of that only later.
            let current = try window.subscribeReading()
            defer { current.cancel() }
            guard current.snapshot().catchUp == nil else { throw FfiTimelineError.FocusMissing }
            return nil
        }
    }

    private func seekOldestSkipped() async throws -> ConversationPlace? {
        let seek = try window.seekCatchUp(config: .conversation)
        return try await withReleased(
            open: {
                try await withTaskCancellationHandler {
                    try await seek.finish()
                } onCancel: {
                    seek.cancel()
                }
            },
            release: { $0.release() },
            body: { found in
                let subscription = try found.subscribeReading()
                defer { subscription.cancel() }
                guard let id = subscription.snapshot().catchUp?.startTargetId else { return nil }
                return .messageId(id)
            }
        )
    }

    /// What this device knows of a message of the conversation, also of one that is in no window.
    /// Away from the main thread: it may look through all the history there is.
    @concurrent
    public func original(_ messageId: String) async -> MessageRow.Reply.Original {
        MessageRow.Reply.Original(try? window.original(messageId: messageId))
    }

    /// The same at once, for a message whose row is loaded. Nil for any other.
    public func loadedOriginal(_ messageId: String) -> MessageRow.Reply.Original? {
        timeline.image?.rows.lazy.compactMap(\.message).first { $0.id == messageId }?.asOriginal
    }

    /// Forgets what the reader skipped, as they asked. It counts as read then.
    public func clearCatchUp() async throws {
        try await window.clearCatchUp()
    }

    /// What stands at a gap in the rows this window has now.
    public func notice(at gap: FfiHistoryGap, isOnline: Bool) -> HistoryProgress.GapNotice {
        let newest = timeline.image?.rows.last { row in
            switch row.id {
            case .message, .gap: true
            default: false
            }
        }
        return history.notice(at: gap, isAtNewest: newest?.id == .gap(gap), isOnline: isOnline)
    }

    /// Whether the row of a page that is loading should be seen. A live window loads newer messages
    /// only to fill a gap, which has a notice of its own.
    public func showsLoading(_ direction: FfiTimelineDirection) -> Bool {
        direction == .older || !isLive
    }

    /// Fills a gap that failed, at once when it is near the visible rows.
    public func retry(_ gap: FfiHistoryGap) {
        paging.retry(gap)
        askForHistory()
    }

    /// Loads the page past one end again after it failed, while the reader is near that end.
    public func retry(_ direction: FfiTimelineDirection) {
        paging.retry(direction)
        askForHistory()
    }

    private func followConnection() async throws {
        try await PapoModel.follow(session.observeConnection()) { status in
            self.connection = status.state == .online ? status.generation : nil
            // Whatever failed most likely failed for want of one.
            if status.state == .online {
                self.paging.retryAll()
                self.askForHistory()
            }
        }
    }

    /// Asks once on each connection while there are no messages: the screen, which asks for history
    /// as its rows show, has none to draw.
    private func askWhenEmpty() async {
        var asked: UInt64?
        for await (isEmpty, connection) in Observations({
            (self.timeline.image?.isEmpty == true, self.connection)
        }) {
            guard isEmpty else {
                asked = nil
                isKnownEmpty = false
                continue
            }
            guard let connection, connection != asked else { continue }
            asked = connection
            do {
                let page = try await window.paginate(direction: .older)
                isKnownEmpty = page.messageCount == 0 && !page.hasMore
            } catch FfiTimelineError.Busy {
                // Another image follows with the page that was on its way already.
                asked = nil
            } catch  where error.isStaleImage {
                // Another image follows, of the new connection.
                asked = nil
            } catch {
                // What failed most likely failed for want of a connection. The next one asks again.
            }
        }
    }

    private func followReading() async throws {
        let subscription = try window.subscribeReading()
        reading = subscription.snapshot()
        try await PapoModel.follow(subscription) { event in
            // Why a window closed comes with its rows.
            if case .update(let state) = event {
                self.reading = state
                self.markCatchUp()
            }
        }
    }

    /// Equal marks tell no one, so scrolling where nothing glows redraws nothing.
    private func markCatchUp() {
        guard let drawn, let block = reading?.catchUp else {
            catchUp = nil
            return
        }
        catchUp = CatchUpMarks(
            of: block, in: drawn.image.rows.lazy.map(\.id), visible: drawn.rows,
            reachedOldest: history.older == .exhausted)
    }

    /// Only for the rows this window has now. A list that draws them later, because a finger holds
    /// it, would otherwise call for page after page from its older ones.
    private func askForHistory() {
        if let drawn, drawn.image.revision == timeline.image?.revision {
            for request in paging.due(rows: drawn.image.rows.lazy.map(\.id), visible: drawn.rows) {
                Task { await send(request, from: drawn.image.revision) }
            }
        }
        // Equal progress tells no one.
        history = paging.progress
    }

    private func send(_ request: HistoryRequest, from revision: Int) async {
        let answer: HistoryAnswer
        do {
            let page =
                switch request {
                case .page(let direction): try await window.paginate(direction: direction)
                case .gap(let gap): try await window.fillGap(gap: gap)
                }
            answer = .page(hasMore: page.hasMore)
        } catch {
            answer = error.isStaleImage ? .stale : .failed
        }
        paging.answered(request, answer)
        history = paging.progress
        // The rows on screen may call for more without the reader moving. Those from before the answer
        // would only call for the same again: others follow each answer, also after this.
        if drawn?.image.revision != revision {
            askForHistory()
        }
    }

    private func reportSeen() {
        guard let image = drawn?.image,
            let report = reports.due(seen: seen, revision: image.revision)
        else { return }
        Task { await send(report, stamp: image.stamp) }
    }

    private func send(_ report: ReadingReports.Report, stamp: FfiTimelineStamp) async {
        let answer: ReadingReports.Answer
        do {
            try await window.reportVisible(
                stamp: stamp,
                messageIds: report.messageIds,
                continuity: report.isJump ? .discontinuous : .continuous)
            answer = .accepted
        } catch {
            answer = error.isStaleImage ? .stale : .failed
        }
        reports.answered(report, answer)
        reportSeen()
    }
}
