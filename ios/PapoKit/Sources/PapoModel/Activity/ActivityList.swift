//! What Activity shows and what its tab counts: the notifications of every open account in one
//! list. Each `Inbox` reads and marks its own; nothing is kept here.

public import Foundation
public import PapoFFI

/// Which notifications the person wants to see.
public enum ActivityFilter: CaseIterable, Sendable {
    case all
    /// Whose message names the person.
    case mentions
    /// Whose message is in a direct conversation.
    case direct
}

/// Where the message of a notification is.
public enum ActivityPlace: Equatable, Sendable {
    case channel(name: String?)
    case direct
    /// The account has no such conversation, so there is nothing to open.
    case gone
    /// The server has not said yet which conversations there are.
    case unknown
}

/// The notifications of one day, newest first.
public struct ActivityDay: Identifiable, Equatable, Sendable {
    /// Since 1 January 1970, as `DayLabel` takes it.
    public let id: Int64
    public fileprivate(set) var rows: [InboxRow]
}

public enum ActivityContent: Equatable, Sendable {
    /// Not known yet which accounts are saved, or a server that can be heard has not answered yet.
    case loading
    /// There may be some, on a server that did not answer or behind a sign-in. Also without any
    /// account.
    case waiting
    /// Nobody has any, or none of those that were read is one of the wanted ones.
    case empty
    /// Newest first.
    case days([ActivityDay])
}

@MainActor
public struct ActivityList {
    private let accounts: Accounts
    private let open: OpenAccounts
    private let direct: DirectList

    public init(accounts: Accounts, open: OpenAccounts, direct: DirectList) {
        self.accounts = accounts
        self.open = open
        self.direct = direct
    }

    private var openAccounts: [OpenAccount] { accounts.accounts.compactMap { open[$0.id] } }
    private var inboxes: [Inbox] { openAccounts.map(\.inbox) }

    // MARK: What shows

    /// `calendar` says in which time zone the days are.
    public func content(
        _ filter: ActivityFilter, calendar: Calendar = .current
    ) -> ActivityContent {
        let rows = rows.filter { isWanted($0, by: filter) }
        if !rows.isEmpty { return .days(days(of: rows, calendar)) }
        guard accounts.isLoaded else { return .loading }
        let saved = accounts.accounts.map { open[$0.id] }
        if saved.contains(where: { $0?.isAwaitingInbox == true }) { return .loading }
        let everyoneKnows = saved.allSatisfy { $0?.inbox.isLoaded == true }
        return everyoneKnows && !saved.isEmpty ? .empty : .waiting
    }

    public func place(of row: InboxRow) -> ActivityPlace {
        if isDirect(row) { return .direct }
        guard let account = open[row.account] else { return .unknown }
        if let channel = account.channels.channels.first(where: { $0.id == row.channelId }) {
            return .channel(name: channel.name)
        }
        let isListComplete = account.channels.isLoaded && account.badges.isComplete
        return isListComplete ? .gone : .unknown
    }

    /// How many of those that were read so far are new to the person. No server says how many
    /// there are in all.
    public var badge: UnreadBadge {
        let count = inboxes.reduce(0) { $0 + $1.unread.count }
        return UnreadBadge(mentions: count, mayBeMore: false, hasUnread: false)
    }

    /// What keeps every account from hearing its server.
    public var trouble: ConnectionTrouble? {
        ConnectionTrouble.shared(by: openAccounts.map(\.facts.connection))
    }

    /// The accounts of which some could not be read. Not when `trouble` says why already, nor while
    /// theirs may be over in a moment.
    public var incomplete: [OpenAccount] {
        guard trouble == nil else { return [] }
        return openAccounts.filter {
            $0.inbox.missing != nil && $0.facts.connection.trouble != .reconnecting
        }
    }

    private func isWanted(_ row: InboxRow, by filter: ActivityFilter) -> Bool {
        switch filter {
        case .all: true
        case .mentions: row.namesYou
        case .direct: isDirect(row)
        }
    }

    private func isDirect(_ row: InboxRow) -> Bool { direct[row.account, row.channelId] != nil }

    private func days(of rows: [InboxRow], _ calendar: Calendar) -> [ActivityDay] {
        rows.reduce(into: []) { days, row in
            let day = DayLabel.day(of: row.madeAt, calendar)
            if days.last?.id == day {
                days[days.count - 1].rows.append(row)
            } else {
                days.append(ActivityDay(id: day, rows: [row]))
            }
        }
    }

    // MARK: Older ones

    /// Newest first, as far back as nothing can come in between any more.
    private var rows: [InboxRow] {
        let rows = inboxes.flatMap(\.rows).sorted { $0.madeAt > $1.madeAt }
        guard let horizon else { return rows }
        return Array(rows.prefix { $0.madeAt >= horizon })
    }

    /// Before that, the server of some account may have notifications that were not read yet.
    private var horizon: Date? { inboxes.compactMap(\.horizon).max() }

    /// Whether there are older ones than those that show.
    public var hasMore: Bool { horizon != nil }

    /// Reads the next ones that would show, from the server that has them.
    public func loadOlder() async {
        for inbox in inboxes where inbox.horizon != nil && inbox.horizon == horizon {
            await inbox.loadOlder()
        }
    }

    // MARK: What the person does

    /// Reads them again from every server. Returns once each has answered or failed.
    public func reload() async {
        await withTaskGroup(of: Void.self) { group in
            for inbox in inboxes {
                group.addTask { await inbox.reload() }
            }
        }
    }

    public func markRead(_ row: InboxRow) async throws {
        try await open[row.account]?.inbox.markRead([row.id])
    }

    /// Marks all that were read from the servers so far. One server that fails does not keep the
    /// others from it; then this throws.
    public func markAllRead() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for inbox in inboxes {
                let unread = Set(inbox.unread.map(\.id))
                if !unread.isEmpty {
                    group.addTask { try await inbox.markRead(unread) }
                }
            }
            // Leaving at the first failure would not end the others: they do not hear of it.
            try await group.waitForAll()
        }
    }
}

extension Inbox {
    fileprivate var unread: [InboxRow] { rows.filter { !$0.isRead } }

    /// The time of the last one that was read, when there are older ones. One that could not be
    /// read does not hold back those of the others.
    fileprivate var horizon: Date? { hasMore && missing == nil ? rows.last?.madeAt : nil }
}

extension OpenAccount {
    /// Without a connection nobody can say when the server's answer comes.
    fileprivate var isAwaitingInbox: Bool {
        !inbox.isLoaded && inbox.missing == nil && facts.connection.trouble == nil
    }
}
