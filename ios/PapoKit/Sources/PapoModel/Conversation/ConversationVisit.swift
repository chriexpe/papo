//! One visit to a conversation: the windows it opens one after another, the jumps between places,
//! and what only the visit remembers. `ConversationWindow` owns the rows and the reading of one
//! window; the list on screen moves where this sends it and says what it shows.

public import Observation
public import PapoFFI

/// Make one when the conversation opens, and keep it until the person leaves.
@MainActor
@Observable
public final class ConversationVisit {
    /// What the reader asked for and waits to see. What was shown stays until it is there.
    public enum Journey: Equatable, Sendable {
        /// The newest message, or the first of the new ones.
        case new
        /// The message that a reply answers.
        case original
        case pinned
        case oldestSkipped
    }

    /// The window on screen, and where its list opens.
    public struct Stage {
        public let window: ConversationWindow
        public let opening: ListPlace
    }

    /// Nil until the first window has rows.
    public private(set) var stage: Stage?
    /// Where the list of this window goes next. Each request is another one, also to the same place.
    public private(set) var move: ListMove?

    /// The jump on its way; nil when there is none.
    public private(set) var journey: Journey?
    /// The jump that did not work. The screen says so and calls `forgetFailedJourney`.
    public private(set) var failedJourney: Journey?

    /// The message a jump landed on, for a moment.
    public private(set) var lit: String?
    /// The message that the "New messages" line stands above.
    public var newLine: String? { line.messageId }
    /// Of the most messages that were skipped at once, how many are left; nil while that is unknown.
    public var skippedShare: Double? { share.left }
    /// Whether the list is at the newest message there is.
    public private(set) var isAtNewest = true

    /// Whether the messages can be read: the app is in front and nothing covers them. What shows
    /// meanwhile is not reported.
    public var isWatched = false {
        didSet {
            guard isWatched != oldValue else { return }
            if !isWatched { stage?.window.readingInterrupted() }
            reportDrawn()
        }
    }

    /// Why there is no window; nil while the first one opens.
    private var failure: (any Error)?
    private var line = NewMessagesLine()
    private var share = CatchUpShare()
    /// Whether ↓ led to the first new message already, since the reader last moved the list.
    private var sawFirstNew = false

    private let session: FfiSession
    private let channelId: String
    private let config: FfiTimelineConfig

    /// The message that the conversation is opened for. Nil once the reader is there or went
    /// elsewhere, and when the server does not have it either.
    @ObservationIgnored private var destination: String?
    /// Whether the account hears its server. Nil until that is known.
    @ObservationIgnored private var isOnline: Bool?
    /// What the list drew last.
    @ObservationIgnored private var drawn: (image: TimelineImage, shown: ShownRows)?
    /// Keeps the shown window open.
    @ObservationIgnored private var staying: Task<Void, Never>?
    /// Opens the window that comes next, or looks for its place.
    @ObservationIgnored private var travelling: Task<Void, Never>?
    @ObservationIgnored private var lighting: Task<Void, Never>?

    /// Opens at the message `messageId` first, as from a notification, and lights it. Without one,
    /// or when this device cannot find it, at the newest message. What was not found without a
    /// connection is looked for again once there is one.
    public init(
        session: FfiSession, channelId: String, at messageId: String? = nil,
        config: FfiTimelineConfig = .conversation
    ) {
        self.session = session
        self.channelId = channelId
        self.config = config
        destination = messageId
    }

    /// Opens the conversation and keeps it open until the task is cancelled: where `init` says the
    /// first time, and where its reader was when it is called again, as for a page that was out of
    /// sight and is back.
    public func stay() async {
        reopen(at: isAtNewest ? nil : drawn?.shown.seen.first)
        isOnline = nil
        await keepFollowing {
            try await PapoModel.follow(self.session.observeConnection()) { status in
                self.connectionChanged(isOnline: status.state == .online)
            }
        }
        for task in [travelling, staying, lighting] { task?.cancel() }
        lit = nil
    }

    private func connectionChanged(isOnline: Bool) {
        let wasOffline = self.isOnline == false
        self.isOnline = isOnline
        guard isOnline else { return }
        if failure != nil {
            retry()
        } else if let destination, wasOffline || stage != nil {
            // Until now it was looked for only among what this device has.
            open(.messageIfFound(destination), at: .message(destination))
        }
    }

    /// Opens the conversation again after it did not open, or was closed.
    public func retry() {
        reopen(at: nil)
    }

    /// Call it when the conversation is listed again after it was not. A direct one that somebody
    /// closed comes back with the next message.
    public func listedAgain() {
        if case .closed = content(during: nil, isListed: true) { retry() }
    }

    /// At this message, or at the newest one without it or when it is gone. A reader who never got
    /// to the message that they came for is still led to that one.
    private func reopen(at messageId: String?) {
        failure = nil
        stage = nil
        if let destination {
            return open(.messageIfFound(destination), at: .message(destination))
        }
        guard let messageId else { return open(.newest, at: .newest) }
        travel(as: nil) {
            do {
                try await self.stay(at: .messageId(messageId), showing: .message(messageId))
            } catch FfiTimelineError.AnchorDeleted, FfiTimelineError.FocusMissing {
                try await self.stay(at: .newest, showing: .newest)
            }
        }
    }

    // MARK: What shows

    /// What the screen shows. `trouble` is what keeps the account from hearing its server, and
    /// `isListed` is false once the account's channels and direct conversations are known and this
    /// is none of them: the SDK waits for such a one, which may never come.
    public func content(during trouble: ConnectionTrouble?, isListed: Bool) -> ConversationContent {
        ConversationContent(
            of: stage?.window, failure: failure, during: trouble, isListed: isListed)
    }

    /// Where ↓ leads; nil when there is nothing for it to do.
    public var wayDown: WayDown? {
        stage?.window.wayDown(atNewest: isAtNewest, sawFirstNew: sawFirstNew)
    }

    /// Whether the hourglass has something to lead to.
    public var isBehind: Bool { stage?.window.reading?.catchUp != nil }

    /// The list of `window` drew `image` and shows these rows of it. `atEnd` says that nothing is
    /// below them. A list that another one replaced a moment ago is not listened to.
    ///
    /// Call it for every image that is drawn and whenever other rows show, but not while the list is
    /// on its way somewhere: what flies past is not read.
    public func drew(
        _ image: TimelineImage, _ shown: ShownRows, atEnd: Bool, in window: ConversationWindow
    ) {
        guard window === stage?.window else { return }
        drawn = (image, shown)
        isAtNewest = atEnd && window.isLive
        if isAtNewest { sawFirstNew = false }
        line = line.showing(image.rows, seesNewest: isAtNewest && isWatched)
        reportDrawn()
        if atEnd, window.reachedNewest, travelling == nil {
            open(.newest, at: .newest)
        }
    }

    /// The reader moves the list by hand, so ↓ starts over with its first step.
    public func movedByHand() {
        sawFirstNew = false
        destination = nil
    }

    private func reportDrawn() {
        guard let drawn, let window = stage?.window else { return }
        window.rowsShown(
            drawn.shown.rows, seen: isWatched ? drawn.shown.seen : [], of: drawn.image)
    }

    // MARK: Going somewhere

    public func goToNewest() {
        guard let window = stage?.window else { return }
        destination = nil
        guard window.isLive else { return open(.newest, at: .newest, as: .new) }
        cancelJourney()
        if !isAtNewest { send(to: .newest) }
    }

    /// Takes the step that `wayDown` names.
    public func goDown() {
        switch wayDown {
        case .firstNew(let cursor):
            go(to: cursor.id, orOpen: .message(cursor), as: .new)
            sawFirstNew = true
        case .newest:
            goToNewest()
        case .clearsCatchUp:
            guard let window = stage?.window else { return }
            // The buttons stay when it fails, and can be pressed again.
            Task { try? await window.clearCatchUp() }
        case nil:
            break
        }
    }

    /// Goes to the message that a reply answers.
    public func goToOriginal(_ messageId: String) {
        go(to: messageId, orOpen: .messageId(messageId), as: .original)
    }

    /// Goes to a message that `PinnedMessages` has, however far back it is.
    public func goToPinned(_ message: MessageRow) {
        guard let createdAt = message.message?.snapshot().createdAt else { return }
        let cursor = FfiHistoryCursor(createdAt: createdAt, id: message.id)
        go(to: message.id, orOpen: .message(cursor), as: .pinned)
    }

    /// Goes to the oldest message the reader skipped, and loads the history before it if need be.
    public func goToOldestSkipped() {
        guard let window = stage?.window else { return }
        destination = nil
        if let id = window.oldestSkipped {
            go(to: id, orOpen: .messageId(id), as: .oldestSkipped)
            return
        }
        travel(as: .oldestSkipped) {
            let place = try await window.findOldestSkipped()
            try Task.checkCancellation()
            if case .messageId(let id) = place {
                try await self.stay(at: .messageId(id), showing: .message(id))
            } else {
                // It was all read meanwhile.
                self.cancelJourney()
            }
        }
    }

    /// Stays where the reader is, which is at the newest message when nothing shows yet.
    public func cancelJourney() {
        stopTravelling()
        if stage == nil { open(.newest, at: .newest) }
    }

    private func stopTravelling() {
        travelling?.cancel()
        travelling = nil
        journey = nil
    }

    public func forgetFailedJourney() {
        failedJourney = nil
    }

    private func go(to messageId: String, orOpen place: ConversationPlace, as journey: Journey) {
        destination = nil
        guard let rows = stage?.window.timeline.image?.rows else {
            // Pins can be there before the messages are, and when those did not open.
            failure = nil
            return open(place, at: .message(messageId), as: journey)
        }
        if rows.contains(where: { $0.id == .message(messageId) }) {
            cancelJourney()
            send(to: .message(messageId))
            light(messageId)
        } else {
            open(place, at: .message(messageId), as: journey)
        }
    }

    private func send(to place: ListPlace) {
        stage?.window.readingInterrupted()
        move = ListMove(place: place, number: (move?.number ?? 0) + 1)
    }

    private func light(_ messageId: String) {
        lighting?.cancel()
        lit = messageId
        lighting = Task {
            guard (try? await Task.sleep(for: .milliseconds(1800))) != nil else { return }
            lit = nil
        }
    }

    // MARK: Windows

    private func open(
        _ place: ConversationPlace, at opening: ListPlace, as journey: Journey? = nil
    ) {
        travel(as: journey) { try await self.stay(at: place, showing: opening) }
    }

    /// Starts on the way to another window, in place of whatever was on its way.
    private func travel(
        as journey: Journey?, _ body: @escaping @MainActor () async throws -> Void
    ) {
        stopTravelling()
        failedJourney = nil
        self.journey = journey
        travelling = Task {
            do {
                try await body()
            } catch  where !Task.isCancelled {
                gaveUp(error)
            } catch {
                // The reader went elsewhere, or left.
            }
        }
    }

    /// Opens a window, moves in once it has rows, and keeps it open until the next one is there.
    private func stay(at place: ConversationPlace, showing opening: ListPlace) async throws {
        try await session.withConversation(channelId: channelId, at: place, config: config) {
            window in
            async let followed: Void = follow(window)
            for await isReady in Observations({ window.isReady }) where isReady { break }
            try Task.checkCancellation()
            arrive(in: window, at: window.has(opening) ? opening : .newest)
            async let counted: Void = countSkipped(in: window)
            _ = await (followed, counted)
        }
    }

    /// The task that travelled here stays, and lets go of the window that was shown until now.
    private func arrive(in window: ConversationWindow, at opening: ListPlace) {
        let isJump = journey != nil || destination != nil
        if opening != .newest || isOnline == true { destination = nil }
        staying?.cancel()
        staying = travelling
        travelling = nil
        journey = nil
        move = nil
        drawn = nil
        stage = Stage(window: window, opening: opening)
        isAtNewest = window.isLive && opening == .newest
        line = line.showing(
            window.timeline.image?.rows ?? [], seesNewest: isAtNewest && isWatched)
        if isJump, case .message(let messageId) = opening { light(messageId) }
    }

    /// Without a journey nobody waits for it: the conversation is opening, or the reader came to the
    /// newest message on foot and is asked nothing.
    private func gaveUp(_ error: any Error) {
        let failed = journey
        travelling = nil
        journey = nil
        if stage == nil {
            // One message that cannot be shown does not keep the conversation from opening.
            if failed == nil { failure = error } else { open(.newest, at: .newest) }
        }
        // Last, since setting out again forgets it.
        failedJourney = failed
    }

    private func follow(_ window: ConversationWindow) async {
        await keepFollowing(
            { try await window.follow() }, while: { window.timeline.closedReason == nil })
    }

    private func countSkipped(in window: ConversationWindow) async {
        for await (isBehind, marks) in Observations({
            (window.reading?.catchUp != nil, window.catchUp)
        }) {
            share.update(isBehind: isBehind, marks)
        }
    }

    /// Starts again from the current state when following fails, until the session closes: what
    /// stopped changing would look right and be wrong.
    private func keepFollowing(
        _ follow: @MainActor () async throws -> Void,
        while isNeeded: @MainActor () -> Bool = { true }
    ) async {
        while !Task.isCancelled, !session.isClosed(), isNeeded() {
            try? await follow()
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}

extension ConversationWindow {
    /// Whether it can take the place of another window without anything missing for a moment.
    fileprivate var isReady: Bool {
        timeline.closedReason != nil || (timeline.image != nil && reading != nil)
    }

    fileprivate func has(_ place: ListPlace) -> Bool {
        guard case .message(let messageId) = place else { return true }
        return timeline.image?.rows.contains { $0.id == .message(messageId) } == true
    }
}
