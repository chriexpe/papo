import Foundation
import Observation
import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct ActivityListTests {
    /// Everything that Activity looks at, followed as the app does.
    @MainActor
    private struct Activity {
        let accounts: Accounts
        let direct = DirectList()
        let open = OpenAccounts()

        var list: ActivityList { ActivityList(accounts: accounts, open: open, direct: direct) }
        var content: ActivityContent { content(.all) }
        var rows: [InboxRow] { rows(.all) }
        /// The minutes that the rows are of.
        var minutes: [Int] { minutes(.all) }

        func content(_ filter: ActivityFilter) -> ActivityContent {
            list.content(filter, calendar: .greenwich)
        }

        func rows(_ filter: ActivityFilter) -> [InboxRow] {
            guard case .days(let days) = content(filter) else { return [] }
            return days.flatMap(\.rows)
        }

        func minutes(_ filter: ActivityFilter) -> [Int] {
            rows(filter).map { Int($0.madeAt.timeIntervalSince1970 - 1_767_225_600) / 60 }
        }
    }

    private func withActivity(
        _ proof: FfiProductionProof, body: @MainActor (Activity) async throws -> Void
    ) async throws {
        let activity = Activity(accounts: Accounts(client: try proof.client()))
        #expect(activity.content == .loading)
        let saved = Task { try await activity.accounts.follow() }
        let opening = Task { await activity.open.follow(activity.accounts) }
        let listing = Task { await activity.direct.follow(activity.accounts) }
        try await body(activity)
        listing.cancel()
        await listing.value
        opening.cancel()
        await opening.value
        saved.cancel()
        try await saved.value
    }

    /// As `withActivity`, with an account on each of the two servers, both read.
    private func withTwoServers(
        prepare: @MainActor (FfiProductionProof) async throws -> Void,
        body:
            @MainActor (
                FfiProductionProof, Activity, _ first: FfiAccountId
            ) async throws -> Void
    ) async throws {
        try await withProof { proof in
            try await prepare(proof)
            let first = try await proof.login(server: .primary)
            let second = try await proof.login(server: .secondary)
            try await withActivity(proof) { activity in
                try await eventually {
                    [first, second].allSatisfy {
                        activity.open[$0.account()]?.inbox.isLoaded == true
                    }
                }
                try await body(proof, activity, first.account())
            }
        }
    }

    // MARK: One list

    @Test(.timeLimit(.minutes(1)))
    func theAccountsShareOneListByTime() async throws {
        try await withTwoServers { proof in
            let channel = proof.channelIds(server: .primary)[0]
            try await proof.setNotifications(
                server: .primary,
                notifications: [.number(3, in: channel), .number(4, in: channel)])
            try await proof.setNotifications(
                server: .secondary,
                notifications: [.number(1, in: channel), .number(3, in: channel)])
        } body: { _, activity, first in
            #expect(activity.minutes == [4, 3, 3, 1])
            #expect(activity.rows.first?.account == first)
            // Those of the same minute have the same ID on their servers.
            #expect(Set(activity.rows.map(\.id)).count == 4)
            #expect(activity.list.badge.count == "4")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func everyDayStandsForItself() async throws {
        try await withProofServer { proof, _ in
            let channel = proof.channelIds(server: .primary)[0]
            let day = 24 * 60
            try await proof.setNotifications(
                server: .primary,
                notifications: [0, day - 1, day, 3 * day].map { .number($0, in: channel) })
            try await withActivity(proof) { activity in
                try await eventually { activity.rows.count == 4 }
                guard case .days(let days) = activity.content else { return }
                #expect(days.map(\.id) == [20_457, 20_455, 20_454])
                #expect(days.map(\.rows.count) == [1, 1, 2])
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatMayStillBeInterruptedWaitsForTheOtherServer() async throws {
        try await withTwoServers { proof in
            try await proof.setNotifications(server: .primary, minutes: 1...130)
            try await proof.setNotifications(server: .secondary, minutes: 0...0)
        } body: { _, activity, _ in
            // The first server has more from before minute 31, so the second one's does not show.
            #expect(activity.minutes == Array((31...130).reversed()))
            #expect(activity.list.hasMore)
            #expect(activity.list.badge.count == "99+")

            await activity.list.loadOlder()
            #expect(activity.minutes == (1...130).reversed() + [0])
            #expect(!activity.list.hasMore)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatFailsHoldsUpNobody() async throws {
        try await withTwoServers { proof in
            try await proof.setNotifications(server: .primary, minutes: 1...130)
            try await proof.setNotifications(server: .secondary, minutes: 0...0)
        } body: { proof, activity, first in
            try await proof.failNextNotifications(server: .primary)
            await activity.list.loadOlder()
            #expect(activity.minutes == Array((31...130).reversed()) + [0])
            #expect(activity.list.incomplete.map(\.id) == [first])

            await activity.list.incomplete.first?.inbox.retry()
            #expect(activity.minutes == (1...130).reversed() + [0])
            #expect(activity.list.incomplete.isEmpty)
        }
    }

    // MARK: The filter

    @Test(.timeLimit(.minutes(1)))
    func theFilterTakesFromEveryAccount() async throws {
        try await withTwoServers { proof in
            let channel = proof.channelIds(server: .primary)[0]
            for (server, first) in [(FfiProofServer.primary, 1), (.secondary, 4)] {
                // It is listed once somebody wrote in it.
                let direct = try await proof.setDirectConversations(server: server, members: [1])
                _ = try await proof.publishDirectMessages(server: server, member: 1, count: 1)
                let isFirst = server == .primary
                try await proof.setNotifications(
                    server: server,
                    notifications: [
                        .number(first, in: channel),
                        .number(first + 1, in: direct[0], mentionsAccount: isFirst),
                        .number(first + 2, in: channel, mentionsAccount: true),
                    ])
            }
        } body: { _, activity, _ in
            try await eventually { activity.minutes(.direct) == [5, 2] }
            #expect(activity.minutes == [6, 5, 4, 3, 2, 1])
            #expect(activity.minutes(.mentions) == [6, 3, 2])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilterThatFindsNothingSaysSo() async throws {
        try await withProofServer { proof, _ in
            try await proof.setNotifications(server: .primary, minutes: 1...1)
            try await withActivity(proof) { activity in
                try await eventually { activity.minutes == [1] }
                #expect(activity.content(.mentions) == .empty)
            }
        }
    }

    // MARK: Where it was

    @Test(.timeLimit(.minutes(1)))
    func aNotificationKnowsItsConversation() async throws {
        try await withProofServer { proof, _ in
            let channel = proof.channelIds(server: .primary)[0]
            let direct = try await proof.setDirectConversations(server: .primary, members: [1])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 1)
            let deleted = "99999999-9999-4999-8999-999999999999"
            try await proof.setNotifications(
                server: .primary,
                notifications: [
                    .number(3, in: channel), .number(2, in: direct[0]), .number(1, in: deleted),
                ])
            #expect(try await proof.renameChannel(server: .primary, index: 0, name: "kitchen"))
            try await withActivity(proof) { activity in
                try await eventually {
                    activity.rows.map(activity.list.place) == [
                        .channel(name: "kitchen"), .direct, .gone,
                    ]
                }
            }
        }
    }

    // MARK: Marking as read

    @Test(.timeLimit(.minutes(1)))
    func markingAllTakesEveryAccountAndAsFarAsItCan() async throws {
        try await withTwoServers { proof in
            try await proof.setNotifications(server: .primary, minutes: 1...2)
            try await proof.setNotifications(server: .secondary, minutes: 1...2)
        } body: { proof, activity, first in
            #expect(activity.list.badge.count == "4")
            try await proof.failNextNotificationMarking(server: .primary)
            await #expect(throws: (any Error).self) { try await activity.list.markAllRead() }
            #expect(activity.rows.filter { !$0.isRead }.map(\.account) == [first, first])

            try await activity.list.markAllRead()
            #expect(activity.list.badge.count == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func markingOneLeavesItsTwinOnTheOtherServer() async throws {
        try await withTwoServers { proof in
            try await proof.setNotifications(server: .primary, minutes: 1...1)
            try await proof.setNotifications(server: .secondary, minutes: 1...1)
        } body: { _, activity, _ in
            let row = try #require(activity.rows.first)
            try await activity.list.markRead(row)
            #expect(activity.rows.map(\.isRead) == [true, false])
        }
    }

    // MARK: What stands in its place

    @Test(.timeLimit(.minutes(1)))
    func thatThereAreNoneIsSaidOnlyWhenEveryAccountSaidSo() async throws {
        try await withProof { proof in
            try await withActivity(proof) { activity in
                // Nobody has an account yet.
                try await eventually { activity.content == .waiting }
                let hold = try await proof.holdNotifications(server: .primary)
                _ = try await proof.login(server: .primary)
                try await hold.started()
                try await eventually { activity.content == .loading }
                hold.release()
                try await eventually { activity.content == .empty }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatDidNotAnswerMayHaveSome() async throws {
        try await withProof { proof in
            try await proof.failNextNotifications(server: .primary)
            let session = try await proof.login(server: .primary)
            try await withActivity(proof) { activity in
                try await eventually { activity.list.incomplete.map(\.id) == [session.account()] }
                #expect(activity.content == .waiting)
                await activity.list.reload()
                #expect(activity.content == .empty)
                #expect(activity.list.incomplete.isEmpty)
            }
        }
    }
}

extension Calendar {
    fileprivate static var greenwich: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }
}
