//! What a server wrote down about what people did on it: read in pages, narrowed by filters, and one
//! person's part of it. How an entry reads is the app's.

import Foundation
public import Observation
public import PapoFFI

/// What one visit to the page reads. Another visit gets a fresh one: anything may have happened since.
@MainActor
@Observable
public final class AuditLog {
    public enum Reading: Equatable, Sendable {
        case unread
        case failed
        case read
    }

    public struct Entry: Identifiable, Sendable {
        public let id: String
        public let moment: Date
        public let event: FfiAuditEvent

        /// Nil without an ID or a time. The SDK takes no page with such an entry.
        fileprivate init?(_ event: FfiAuditEvent) {
            guard let id = event.id, let atUs = event.atUs else { return nil }
            (self.id, moment, self.event) = (id, Date(unixMicroseconds: atUs), event)
        }
    }

    /// Entries of one day after each other.
    public struct Day: Identifiable, Sendable {
        /// Since 1 January 1970.
        public let day: Int64
        public let entries: [Entry]

        public var id: Int64 { day }
    }

    /// Everything but the person. After a change of what `question` asks for, somebody has to `read`.
    public var filter = FfiAuditFilter.everything
    /// Part of a name, an @username, or the start of an ID. The server cannot look for people, so this
    /// finds only what was read already.
    public var person = ""

    public private(set) var reading = Reading.unread
    /// Whether the next page is on its way.
    public private(set) var isReadingOn = false
    /// Whether the next page did not come.
    public private(set) var failedToReadOn = false

    /// Finds what `person` did or had done to them. Follows it, and may be a moment behind.
    private var search: FfiAuditPersonSearch?
    private var entries: [Entry] = []
    private var next: FfiAuditCursor?
    /// What `next` goes on with. A cursor continues no other request, not even one that differs only
    /// in the moment from which it counts seven days back.
    @ObservationIgnored private var request: FfiAuditRequest?
    /// Goes up with every reading. The answer to an older one is dropped.
    @ObservationIgnored private var revision = 0
    private let account: OpenAccount

    public init(_ account: OpenAccount) { self.account = account }

    // MARK: - What it shows

    /// The part of the filter that a request carries.
    public var question: FfiAuditFilter {
        var question = filter
        question.family = nil
        return question
    }

    public var isNarrowed: Bool { filter != .everything || !person.isEmpty }

    /// Whether the server has entries after those that were read. That none of these fits does not mean
    /// that none of the others does.
    public var hasMore: Bool { next != nil }

    /// What was read and fits, in the server's order.
    public var days: [Day] { days(calendar: .current) }

    func days(calendar: Calendar) -> [Day] {
        let search = person.isEmpty ? nil : search
        var days: [(day: Int64, entries: [Entry])] = []
        for entry in entries where filter.family == nil || entry.event.family == filter.family {
            guard search?.finds(actor: entry.event.actor, target: entry.event.target) != false
            else { continue }
            let day = DayLabel.day(of: entry.moment, calendar)
            if days.last?.day != day { days.append((day, [])) }
            days[days.count - 1].entries.append(entry)
        }
        return days.map(Day.init)
    }

    /// Takes every filter away, the person too.
    public func clearFilters() {
        filter = .everything
        person = ""
    }

    // MARK: - Looking for a person

    /// Everything that the SDK's search depends on: it knows the people of its moment, and a name may
    /// change.
    private struct Question: Sendable {
        let person: String
        let people: [FfiMemberItem]
    }

    /// Looks `person` up again whenever it or the server's people change, until the task is cancelled.
    public func followPerson() async {
        let session = account.session
        for await question in Observations({ self.asked }) {
            guard let question else {
                search = nil
                continue
            }
            // A large server has thousands of people.
            let search = try? await runBlocking {
                session.auditPersonSearch(typed: question.person)
            }
            guard !Task.isCancelled else { return }
            self.search = search
        }
    }

    /// Nil while nobody is looked for.
    private var asked: Question? {
        person.isEmpty ? nil : Question(person: person, people: account.people.members)
    }

    // MARK: - Reading

    /// Asks if `question` has no answer yet.
    public func readUnlessKnown() async {
        if reading != .read || answered != question { await read() }
    }

    /// Asks from the start, as `question` has it now. What is there stays until the answer comes if it
    /// answers the same question.
    public func read(now: Date = .now, calendar: Calendar = .current) async {
        guard
            let asked = try? auditRequest(
                filter: question, nowUs: now.unixMicroseconds,
                todayStartUs: calendar.startOfDay(for: now).unixMicroseconds)
        else { return }
        revision += 1
        let started = revision
        if answered != question { forget() }
        isReadingOn = false
        failedToReadOn = false
        let question = question
        let page = try? await page(of: asked, after: nil)
        guard started == revision else { return }
        guard let page else {
            // Whoever left the page is told nothing, and what was read before still stands.
            if !Task.isCancelled, reading != .read { reading = .failed }
            return
        }
        answered = question
        request = asked
        entries = page.entries.compactMap { Entry($0.event) }
        next = page.next
        reading = .read
    }

    /// Reads the next page. Starts again when the server does not go on from here any more, as after a
    /// new connection.
    public func readOn() async {
        guard let request, let cursor = next, !isReadingOn else { return }
        revision += 1
        let started = revision
        isReadingOn = true
        failedToReadOn = false
        do {
            let page = try await page(of: request, after: cursor)
            guard started == revision else { return }
            entries += page.entries.compactMap { Entry($0.event) }
            next = page.next
            isReadingOn = false
        } catch {
            guard started == revision else { return }
            isReadingOn = false
            if case FfiOperationError.InvalidInput = error {
                await read()
            } else {
                failedToReadOn = true
            }
        }
    }

    /// The question that `entries` answers. Nil before the first answer.
    @ObservationIgnored private var answered: FfiAuditFilter?

    private func forget() {
        (entries, next, request, answered) = ([], nil, nil, nil)
        reading = .unread
    }

    private func page(
        of request: FfiAuditRequest, after cursor: FfiAuditCursor?
    ) async throws -> FfiAuditPage {
        let result = try await account.session.operations().auditLogs(
            request: request, cursor: cursor)
        guard case .audit(let page) = result.value else { throw FfiOperationError.InvalidData }
        return page
    }
}

extension FfiAuditFilter {
    /// All of the log, the newest first.
    public static let everything = FfiAuditFilter(
        deleted: false, family: nil, channel: nil, period: .any, oldestFirst: false)
}
