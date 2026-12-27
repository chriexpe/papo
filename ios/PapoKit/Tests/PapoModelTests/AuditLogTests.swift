//! Reading a server's audit log: its pages, its filters, and the part of one person.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct AuditLogTests {
    /// Noon of some day, in the calendar of these tests.
    private static let now = Date(timeIntervalSince1970: 1_790_078_400)
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func entry(
        _ action: String, hoursAgo: Int, by actor: String = "alice", target: UInt32? = nil,
        channel: UInt32? = nil, name: String? = nil
    ) -> FfiProofAuditEntry {
        let moment = now.addingTimeInterval(-3600 * Double(hoursAgo))
        return FfiProofAuditEntry(
            action: action, atUs: Int64(moment.timeIntervalSince1970) * 1_000_000, actor: actor,
            target: target, channel: channel, name: name)
    }

    private func withLog(
        _ entries: [FfiProofAuditEntry],
        body: @MainActor (FfiProductionProof, AuditLog, OpenAccount) async throws -> Void
    ) async throws {
        try await withProof { proof in
            try await proof.makeAccountOwner(server: .primary)
            try await proof.setAuditLog(server: .primary, entries: entries)
            let session = try await proof.login(server: .primary)
            try await session.online()
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            try await eventually { !account.people.members.isEmpty }
            try await body(proof, AuditLog(account), account)
            following.cancel()
            await following.value
        }
    }

    private func read(_ log: AuditLog) async {
        await log.read(now: Self.now, calendar: Self.calendar)
    }

    private func shown(_ log: AuditLog) -> [[FfiAuditDeed]] {
        log.days(calendar: Self.calendar).map { $0.entries.map(\.event.deed) }
    }

    private func count(_ log: AuditLog) -> Int { shown(log).joined().count }

    @Test(.timeLimit(.minutes(1)))
    func theEntriesOfADayStandTogetherTheNewestFirst() async throws {
        try await withLog([
            Self.entry("message.create", hoursAgo: 30, channel: 0),
            Self.entry("emoji.create", hoursAgo: 2, name: "cat"),
            Self.entry("message.delete", hoursAgo: 1, channel: 0),
        ]) { _, log, _ in
            #expect(log.reading == .unread)
            await read(log)
            #expect(log.reading == .read)
            #expect(
                shown(log) == [
                    [
                        .message(change: .deleted, byWebhook: false),
                        .emoji(added: true, name: "cat"),
                    ],
                    [.message(change: .created, byWebhook: false)],
                ])
            log.filter.oldestFirst = true
            await read(log)
            #expect(shown(log).map(\.count) == [1, 2])
            #expect(shown(log).first?.first == .message(change: .created, byWebhook: false))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theFiltersNarrowWhatIsShown() async throws {
        try await withLog([
            Self.entry("message.create", hoursAgo: 24 * 20, channel: 1),
            Self.entry("message.delete", hoursAgo: 24 * 3, channel: 0),
            Self.entry("channel.create", hoursAgo: 14, channel: 0, name: "general"),
            Self.entry("emoji.create", hoursAgo: 1, name: "cat"),
        ]) { proof, log, _ in
            @MainActor func count(_ change: (inout FfiAuditFilter) -> Void) async -> Int {
                log.clearFilters()
                change(&log.filter)
                #expect(log.isNarrowed)
                await read(log)
                return self.count(log)
            }
            let channel = proof.channelIds(server: .primary)[1]
            #expect(await count { $0.deleted = true } == 1)
            #expect(await count { $0.channel = channel } == 1)
            #expect(await count { $0.period = .today } == 1)
            #expect(await count { $0.period = .week } == 3)
            #expect(await count { $0.period = .month } == 4)
            #expect(await count { $0.family = .messages } == 2)
            log.clearFilters()
            #expect(!log.isNarrowed)
            await read(log)
            #expect(self.count(log) == 4)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPersonIsFoundAsWhoDidItAndAsWhoItWasDoneTo() async throws {
        try await withLog([
            Self.entry("message.create", hoursAgo: 3, by: "nobody-here", channel: 0),
            Self.entry("user.ban", hoursAgo: 2, by: "nobody-here", target: 3),
            Self.entry("message.create", hoursAgo: 1, by: "alice", channel: 0),
        ]) { proof, log, account in
            await read(log)
            let events = log.days(calendar: Self.calendar).flatMap(\.entries).map(\.event)
            let target = try #require(events.compactMap(\.target).first)
            let following = Task { await log.followPerson() }
            defer { following.cancel() }
            log.person = "@alice"
            try await eventually { count(log) == 1 }
            let member = try #require(account.people.members.first { $0.id == target })
            log.narrow(to: .person("@\(try #require(member.username))"))
            try await eventually { shown(log) == [[.ban(banned: true)]] }
            log.person = "zzz"
            try await eventually { shown(log).isEmpty && log.isNarrowed }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onePageComesAfterTheOther() async throws {
        let entries = (0..<250).map { Self.entry("message.create", hoursAgo: $0, channel: 0) }
        try await withLog(entries) { proof, log, _ in
            await read(log)
            #expect(count(log) == 100 && log.hasMore)

            // Nobody matches here, which does not mean that nobody does later.
            let following = Task { await log.followPerson() }
            defer { following.cancel() }
            log.person = "zzz"
            try await eventually { count(log) == 0 && log.hasMore }
            log.person = ""

            try await proof.failNextServerRequest(
                server: .primary, request: .readAuditLog, status: 403)
            await log.readOn()
            #expect(log.failedToReadOn && count(log) == 100 && log.hasMore)
            await log.readOn()
            #expect(!log.failedToReadOn && count(log) == 200)
            await log.readOn()
            #expect(count(log) == 250 && !log.hasMore)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func thePageOfAnEarlierQuestionIsDropped() async throws {
        let entries =
            (0..<150).map { Self.entry("message.create", hoursAgo: $0, channel: 0) }
            + [Self.entry("message.delete", hoursAgo: 200, channel: 0)]
        try await withLog(entries) { proof, log, _ in
            await read(log)
            let hold = try await proof.holdServerRequest(server: .primary, request: .readAuditLog)
            let readingOn = Task { await log.readOn() }
            try await hold.started()
            #expect(log.isReadingOn)
            log.filter.deleted = true
            await read(log)
            #expect(count(log) == 1 && !log.isReadingOn)
            hold.release()
            await readingOn.value
            #expect(count(log) == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatIsKnownIsNotAskedForTwice() async throws {
        try await withLog([Self.entry("server.update", hoursAgo: 1)]) { proof, log, _ in
            await log.readUnlessKnown()
            try await proof.setAuditLog(server: .primary, entries: [])
            // The kind of an entry is told apart here.
            log.filter.family = .server
            await log.readUnlessKnown()
            #expect(count(log) == 1)
            log.filter.oldestFirst = true
            await log.readUnlessKnown()
            #expect(count(log) == 0)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFailedReadingIsTold() async throws {
        try await withLog([]) { proof, log, _ in
            try await proof.failNextServerRequest(
                server: .primary, request: .readAuditLog, status: 403)
            await read(log)
            #expect(log.reading == .failed)
            await read(log)
            #expect(log.reading == .read)
        }
    }

    @Test func aLinkKeepsWhatItStandsFor() throws {
        for link in [AuditLink.person("@zoë.b/c?d"), .channel(id: "a-1")] {
            #expect(AuditLink(try #require(link.url)) == link)
        }
        let website = try #require(URL(string: "https://example.org/@alice"))
        #expect(AuditLink(website) == nil)
    }
}
