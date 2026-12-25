//! The notifications of one account as its server keeps them: the pages that were read so far, and
//! marking them as read. Nobody tells the SDK of a new one, so this reads them again when asked to
//! and for every new connection. `ActivityContent` puts those of all accounts together.

public import Observation
public import PapoFFI

/// The notifications of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class Inbox {
    /// A part that is read by itself.
    public enum Part: Sendable {
        case newest
        /// The next ones before those in `rows`.
        case older
    }

    /// Newest first.
    public private(set) var rows: [InboxRow] = []
    /// Whether the server has said which there are. Until then no rows mean nothing.
    public private(set) var isLoaded = false
    /// What could not be read the last time. What was there before stays.
    public private(set) var missing: Part?
    public private(set) var isReading = false
    /// Whether the server has older ones than those in `rows`.
    public var hasMore: Bool { next != nil }

    private var next: FfiInboxCursor?
    @ObservationIgnored private var records: [InboxRow.ID: FfiNotificationRecord] = [:]

    private let session: FfiSession
    /// The end of the work that was asked for so far.
    @ObservationIgnored private var last: Task<Void, any Error>?
    @ObservationIgnored private var waitingReload: Task<Void, any Error>?
    @ObservationIgnored private var loadingOlder: Task<Void, any Error>?

    init(_ session: FfiSession) {
        self.session = session
    }

    /// Reads them once for each connection until the session ends or the task is cancelled.
    func follow() async throws {
        var readDuring: UInt64?
        try await PapoModel.follow(session.observeConnection()) { status in
            guard status.state == .online, status.generation != readDuring else { return }
            readDuring = status.generation
            await self.reload()
        }
    }

    // MARK: Reading

    /// Reads again as many as there are, and at least the first page. Returns once that worked or
    /// failed.
    public func reload() async {
        // One that has not begun yet will see all that this one would.
        let reload =
            waitingReload
            ?? inTurn {
                self.waitingReload = nil
                await self.read(.newest) { try await self.readAgain() }
            }
        waitingReload = reload
        _ = await reload.result
    }

    /// Reads the next page of older ones, if there are any.
    public func loadOlder() async {
        let load =
            loadingOlder
            ?? inTurn {
                await self.read(.older) { try await self.readOlder() }
                self.loadingOlder = nil
            }
        loadingOlder = load
        _ = await load.result
    }

    /// Reads what is missing.
    public func retry() async {
        switch missing {
        case .newest: await reload()
        case .older: await loadOlder()
        case nil: break
        }
    }

    private func read(_ part: Part, _ request: @MainActor () async throws -> Void) async {
        isReading = true
        defer { isReading = false }
        do {
            try await whileConnected(request)
            if part == .newest || missing == .older { missing = nil }
        } catch {
            // Whatever comes of older ones, it does not bring the newest.
            if missing != .newest { missing = part }
        }
    }

    private func readAgain() async throws {
        var fresh = try await session.inboxPage(before: nil)
        while fresh.rows.count < rows.count, let next = fresh.next {
            fresh.append(try await session.inboxPage(before: next))
        }
        rows = fresh.rows
        records = fresh.records
        next = fresh.next
        isLoaded = true
    }

    private func readOlder() async throws {
        guard let next else { return }
        let page = try await session.inboxPage(before: next)
        rows += page.rows
        records.merge(page.records) { _, new in new }
        self.next = page.next
    }

    // MARK: Marking as read

    /// Marks those of `ids` as read that are here and were not read yet. They change once the
    /// server has done it. Throws what kept it from doing so.
    public func markRead(_ ids: Set<InboxRow.ID>) async throws {
        try await inTurn {
            try await self.whileConnected { try await self.mark(ids) }
        }.value
    }

    private func mark(_ ids: Set<InboxRow.ID>) async throws {
        // The SDK refuses those that it read over an earlier connection.
        let connection = session.generation()
        if unread(of: ids).contains(where: { $0.snapshot().generation != connection }) {
            try await readAgain()
        }
        let unread = unread(of: ids)
        for start in stride(from: 0, to: unread.count, by: Self.mostAtOnce) {
            let batch = unread[start..<min(start + Self.mostAtOnce, unread.count)]
            try await session.markRead(Array(batch))
        }
        rows = rows.map { row in
            var row = row
            if ids.contains(row.id) { row.isRead = true }
            return row
        }
    }

    private func unread(of ids: Set<InboxRow.ID>) -> [FfiNotificationRecord] {
        rows.filter { ids.contains($0.id) && !$0.isRead }.compactMap { records[$0.id] }
    }

    /// The SDK takes no more.
    private static let mostAtOnce = 1000

    // MARK: Order

    /// Runs one after another whatever asks the server, in the order it was asked for: an answer
    /// from before a notification was marked as read would undo that here.
    private func inTurn(
        _ work: @escaping @MainActor () async throws -> Void
    ) -> Task<Void, any Error> {
        let before = last
        let task = Task {
            _ = await before?.result
            try await work()
        }
        last = task
        return task
    }

    /// Starts over when the connection is replaced meanwhile: that ends a request with one of
    /// several errors, none of them about what was asked for.
    private func whileConnected(_ request: @MainActor () async throws -> Void) async throws {
        while true {
            let connection = session.generation()
            do {
                return try await request()
            } catch  where session.generation() != connection && !session.isClosed() {
                // Every further turn takes yet another connection.
            }
        }
    }
}

/// One answer of the server, or several put together.
private struct InboxPages: Sendable {
    var rows: [InboxRow] = []
    var records: [InboxRow.ID: FfiNotificationRecord] = [:]
    /// Where the next older ones begin; nil when there are none.
    var next: FfiInboxCursor?

    init(_ page: FfiInboxPage) {
        for record in page.records {
            guard let row = InboxRow(record.snapshot()) else { continue }
            rows.append(row)
            records[row.id] = record
        }
        next = page.next
    }

    mutating func append(_ older: InboxPages) {
        rows += older.rows
        records.merge(older.records) { _, new in new }
        next = older.next
    }
}

// Alerts come out of the same service, one for each notification and to whoever asks first. Whoever
// shows them needs all of them, so nothing here asks for one.

extension FfiSession {
    /// Reads the rows away from the main actor, which a hundred texts would hold up.
    @concurrent
    fileprivate func inboxPage(before cursor: FfiInboxCursor?) async throws -> InboxPages {
        let service = try notifications()
        defer { service.release() }
        return InboxPages(try await service.inbox(cursor: cursor))
    }

    @concurrent
    fileprivate func markRead(_ records: [FfiNotificationRecord]) async throws {
        let service = try notifications()
        defer { service.release() }
        try await service.markRead(records: records)
    }
}
