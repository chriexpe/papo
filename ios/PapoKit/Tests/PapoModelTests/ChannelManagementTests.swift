//! What somebody who may do so changes about the channels of a server, and what shows until the server
//! has it.

import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct ChannelManagementTests {
    /// The seeded channels `first`, `second` and `third`, a voice channel, and the roles Baker and
    /// Guest.
    @MainActor private struct Kitchen {
        let proof: FfiProductionProof
        let account: OpenAccount
        let seeded: [String]
        let roles: [String]

        var channels: ChannelManagement { account.channelManagement }

        func change(_ change: ChannelChange) async throws {
            try await channels.carryOut(change)
        }

        /// The IDs of the page's rows, without the unseeded voice channel.
        var order: [String] { channels.channels.listed.map(\.id) }

        /// As the server's own list has it, without what is only asked for.
        func server(_ id: String) -> FfiChannelItem? {
            account.channels.channels.first { $0.id == id }
        }

        /// As the server's own list has them, without what is only asked for.
        var listed: [String] { account.channels.channels.listed.map(\.id) }
    }

    private func withKitchen(_ body: @MainActor (Kitchen) async throws -> Void) async throws {
        try await withProof { proof in
            try await proof.makeAccountOwner(server: .primary)
            try await proof.setRoles(server: .primary, names: ["Baker", "Guest"])
            try await proof.announceChannels(server: .primary)
            let session = try await proof.login(server: .primary)
            try await session.online()
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            try await eventually { account.channels.isLoaded && account.roles.all.count == 2 }
            try await body(
                Kitchen(
                    proof: proof, account: account, seeded: proof.channelIds(server: .primary),
                    roles: account.roles.all.map(\.label.id)))
            following.cancel()
            await following.value
        }
    }

    // MARK: - Order

    @Test(.timeLimit(.minutes(1)))
    func aMovedChannelIsThereAtOnceAndStaysThereWhenTheServerHasIt() async throws {
        try await withKitchen { kitchen in
            let before = kitchen.order
            let moved = kitchen.seeded[0]
            let change = FfiProofChannelChange.place(channelId: moved)
            let hold = try await kitchen.proof.holdChannelChange(server: .primary, change: change)
            let move = try #require(kitchen.channels.channels.listed.move(moved, .down))
            let moving = Task { try await kitchen.change(.place(move)) }
            try await hold.started()

            var after = before
            after.swapAt(0, 1)
            #expect(kitchen.order == after)
            #expect(kitchen.listed == before)
            #expect(kitchen.channels.isChanging(.place(channel: moved)))

            hold.release()
            try await moving.value
            #expect(kitchen.order == after)
            try await eventually { kitchen.listed == after }
            try await eventually { !kitchen.channels.isChanging(.place(channel: moved)) }
            #expect(kitchen.order == after)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedMovePutsTheOrderBack() async throws {
        try await withKitchen { kitchen in
            let before = kitchen.order
            let moved = kitchen.seeded[1]
            try await kitchen.proof.failNextChannelChange(
                server: .primary, change: .place(channelId: moved), status: 403)
            let move = try #require(kitchen.channels.channels.listed.move(moved, .up))
            await #expect(throws: FfiOperationError.self) { try await kitchen.change(.place(move)) }
            #expect(kitchen.order == before)
            #expect(!kitchen.channels.isChanging(.place(channel: moved)))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func severalMovesInARowEndInTheOrderOfTheLast() async throws {
        try await withKitchen { kitchen in
            let moved = kitchen.seeded[0]
            let moves = (0..<3).map { _ in
                Task {
                    let move = try #require(kitchen.channels.channels.listed.move(moved, .down))
                    try await kitchen.change(.place(move))
                }
            }
            let expected = Array(kitchen.order.dropFirst()) + [moved]
            for move in moves { try await move.value }
            #expect(kitchen.order == expected)
            try await eventually { kitchen.listed == expected }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChannelGoesIntoACategoryAndChatsListsItThere() async throws {
        try await withKitchen { kitchen in
            try await kitchen.change(.creation(NewChannel(name: "Kitchen", kind: .category)))
            try await eventually { kitchen.account.channels.channels.last?.kind == .category }
            let category = try #require(kitchen.order.last)
            // Without a channel it says nothing in Chats.
            #expect(kitchen.account.channels.channels.sections().map(\.name) == [nil])

            let moved = kitchen.seeded[1]
            let move = try #require(kitchen.channels.channels.listed.move(moved, into: category))
            try await kitchen.change(.place(move))
            try await eventually {
                kitchen.account.channels.channels.sections().last?.channels.map(\.id) == [moved]
            }
            #expect(kitchen.account.channels.channels.sections().last?.name == "Kitchen")

            // Its channels stay when it goes.
            try await kitchen.change(.deletion(channel: category))
            try await eventually { kitchen.channels.isGone(category) }
            #expect(kitchen.channels[moved]?.parentId == nil)
        }
    }

    // MARK: - Words

    @Test(.timeLimit(.minutes(1)))
    func aNameAndATopicAskedForAtOnceBothStay() async throws {
        try await withKitchen { kitchen in
            let channel = kitchen.seeded[0]
            let words = FfiProofChannelChange.words(channelId: channel)
            let hold = try await kitchen.proof.holdChannelChange(server: .primary, change: words)
            let naming = Task { try await kitchen.change(.name("orders", channel: channel)) }
            try await hold.started()
            let explaining = Task { try await kitchen.change(.topic("Bread", channel: channel)) }
            try await eventually { kitchen.channels.isChanging(.topic(channel: channel)) }
            hold.release()
            try await naming.value
            try await explaining.value
            try await eventually { kitchen.channels[channel]?.topic == "Bread" }
            #expect(kitchen.channels[channel]?.name == "orders")

            try await kitchen.change(.topic("", channel: channel))
            try await eventually { kitchen.channels[channel]?.topic == nil }
            #expect(kitchen.channels[channel]?.name == "orders")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNameThatAnotherChannelHasIsRefusedAsThat() async throws {
        try await withKitchen { kitchen in
            let taken = try #require(kitchen.channels[kitchen.seeded[1]]?.name)
            do {
                try await kitchen.change(.name(taken, channel: kitchen.seeded[0]))
                Issue.record("The server took it")
            } catch {
                #expect(
                    ChannelRefusal(error, of: .name(taken, channel: kitchen.seeded[0]))
                        == .nameTaken)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChannelThatIsGoneAlreadyCountsAsDeleted() async throws {
        try await withKitchen { kitchen in
            let deletion = ChannelChange.deletion(channel: kitchen.seeded[0])
            try await kitchen.change(deletion)
            try await eventually { deletion.isSettled(for: kitchen.account) }
            try await kitchen.change(deletion)
        }
    }

    /// Servers leave a hole where a deleted channel stood, and take no place above their number.
    @Test(.timeLimit(.minutes(1)))
    func aPlaceThatTheServerDoesNotHaveIsRefusedForGood() async throws {
        try await withKitchen { kitchen in
            try await kitchen.change(.deletion(channel: kitchen.seeded[0]))
            try await kitchen.change(.creation(NewChannel(name: "Ovens", kind: .category)))
            @MainActor func ovens() -> FfiChannelItem? {
                kitchen.channels.channels.first { $0.name == "Ovens" }
            }
            try await eventually { ovens() != nil }
            let category = try #require(ovens()).id
            let listed = kitchen.channels.channels.listed
            let move = ChannelChange.place(
                try #require(listed.move(kitchen.seeded[1], into: category)))
            do {
                try await kitchen.change(move)
                Issue.record("The server took it")
            } catch {
                #expect(ChannelRefusal(error, of: move) == .noSuchPlace)
            }
        }
    }

    // MARK: - Access

    @Test(.timeLimit(.minutes(1)))
    func theFirstRoleClosesAChannelAndTheLastOneOpensItAgain() async throws {
        try await withKitchen { kitchen in
            let channel = kitchen.seeded[0]
            let baker = kitchen.roles[0]
            #expect(kitchen.channels[channel]?.access == [])
            try await kitchen.change(.newRole(baker, channel: channel))
            try await eventually { kitchen.server(channel)?.access.count == 1 }
            let access = try #require(kitchen.server(channel)?.access.first)
            #expect(access == FfiChannelRoleAccess(newRole: baker))

            try await kitchen.change(.roleRemoval(baker, channel: channel))
            try await eventually { kitchen.channels[channel]?.access == [] }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func twoRightsChangedAtOnceDoNotUndoEachOther() async throws {
        try await withKitchen { kitchen in
            let channel = kitchen.seeded[0]
            let baker = kitchen.roles[0]
            try await kitchen.change(.newRole(baker, channel: channel))
            let request = FfiProofChannelChange.access(channelId: channel, roleId: baker)
            let hold = try await kitchen.proof.holdChannelChange(server: .primary, change: request)
            let sending = Task {
                try await kitchen.change(.right(.send, false, role: baker, channel: channel))
            }
            try await hold.started()
            let deleting = Task {
                try await kitchen.change(.right(.delete, true, role: baker, channel: channel))
            }
            // Both switches stand where they were put before the server has said anything.
            try await eventually { kitchen.channels[channel]?.access.first?.delete == true }
            #expect(kitchen.channels[channel]?.access.first?.send == false)
            hold.release()
            try await sending.value
            try await deleting.value
            try await eventually { kitchen.server(channel)?.access.first?.delete == true }
            #expect(kitchen.server(channel)?.access.first?.send == false)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedRightGoesBack() async throws {
        try await withKitchen { kitchen in
            let channel = kitchen.seeded[0]
            let baker = kitchen.roles[0]
            try await kitchen.change(.newRole(baker, channel: channel))
            try await kitchen.proof.failNextChannelChange(
                server: .primary, change: .access(channelId: channel, roleId: baker), status: 403)
            await #expect(throws: FfiOperationError.self) {
                try await kitchen.change(.right(.read, false, role: baker, channel: channel))
            }
            #expect(kitchen.channels[channel]?.access.first?.read == true)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRightOfARoleThatIsNoLongerListedDoesNotBringItBack() async throws {
        try await withKitchen { kitchen in
            let channel = kitchen.seeded[0]
            let baker = kitchen.roles[0]
            await #expect(throws: FfiOperationError.self) {
                try await kitchen.change(.right(.read, true, role: baker, channel: channel))
            }
            #expect(kitchen.channels[channel]?.access == [])
        }
    }

    // MARK: - Changed elsewhere

    @Test(.timeLimit(.minutes(1)))
    func whatIsChangedElsewhereShowsAndADeletedChannelIsGone() async throws {
        try await withKitchen { kitchen in
            let channel = kitchen.seeded[1]
            #expect(
                try await kitchen.proof.renameChannel(server: .primary, index: 1, name: "renamed"))
            try await eventually { kitchen.channels[channel]?.name == "renamed" }

            // Past this model, which hears of it only from the server.
            let elsewhere = kitchen.account.session.operations()
            _ = try await elsewhere.updateChannelPermissions(
                channelId: channel, roleId: kitchen.roles[1],
                request: FfiChannelRoleAccess(newRole: kitchen.roles[1]).request)
            try await eventually { kitchen.channels[channel]?.access.count == 1 }

            #expect(!kitchen.channels.isGone(channel))
            _ = try await elsewhere.deleteChannel(channelId: channel)
            try await eventually { kitchen.channels.isGone(channel) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anOpenConversationClosesWithItsChannel() async throws {
        try await withKitchen { kitchen in
            let channel = kitchen.seeded[0]
            let session = kitchen.account.session
            try await session.withConversation(channelId: channel, config: .test) { window in
                let following = Task { try await window.follow() }
                try await eventually { !window.timeline.messageIds.isEmpty }
                #expect(window.timeline.closedReason == nil)
                try await kitchen.change(.deletion(channel: channel))
                try await eventually { window.timeline.closedReason?.mayPass == false }
                following.cancel()
                _ = await following.result
            }
        }
    }
}
