import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct PinnedMessagesTests {
    /// The first channel of an account that may pin, with its pins and a window on it.
    @MainActor
    private struct Pinboard {
        let proof: FfiProductionProof
        let session: FfiSession
        let pins: PinnedMessages
        let allowances: MessageAllowances
        let window: ConversationWindow

        var ids: [String]? { pins.messages?.map(\.id) }

        func offered(_ id: String) -> FfiPinChange? {
            window.message(id).flatMap {
                allowances.actions(for: $0, pinned: pins.holds(id))?.pin
            }
        }
    }

    private func withPins(
        mayPin: Bool = true, body: @MainActor (Pinboard, [String]) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            if mayPin { try await proof.letAccountPin(server: .primary) }
            let channel = proof.channelIds(server: .primary)[0]
            let pins = PinnedMessages(of: OpenAccount(session), channelId: channel)
            let allowances = MessageAllowances(session: session, channelId: channel)
            let following = Task { try await pins.follow() }
            let permissions = Task { try await allowances.follow() }
            try await session.withDrawnConversation(channel) { window, _ in
                try await eventually { pins.messages != nil }
                let board = Pinboard(
                    proof: proof, session: session, pins: pins, allowances: allowances,
                    window: window)
                try await body(board, window.timeline.messageIds)
            }
            following.cancel()
            permissions.cancel()
            try await following.value
            try await permissions.value
            #expect(pins.messages == nil && pins.holds(channel) == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theOnePinnedLastComesFirstAndCanBeTakenDown() async throws {
        try await withPins { board, held in
            let (first, second) = (held[3], held[1])
            #expect(board.ids == [])
            try await eventually { board.offered(first) == .pin }
            try await board.pins.setPinned(true, first)
            // At once: the menu may open again before anything else arrives.
            #expect(board.ids == [first] && board.offered(first) == .unpin)
            #expect(board.offered(second) == .pin)

            try await board.pins.setPinned(true, second)
            #expect(board.ids == [second, first])
            try await board.pins.setPinned(false, first)
            #expect(board.ids == [second] && board.offered(first) == .pin)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatOthersPinIsSeenAndOnlyWhoMayCanChangeIt() async throws {
        try await withPins(mayPin: false) { board, held in
            let id = held[0]
            let row = try #require(board.window.message(id))
            try await eventually { board.allowances.actions(for: row)?.reply == true }
            try await board.proof.setPinned(server: .primary, messageId: id, isPinned: true)
            try await eventually { board.ids == [id] }
            #expect(board.offered(id) == nil)

            try await board.proof.letAccountPin(server: .primary)
            try await eventually { board.offered(id) == .unpin }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPinThatWaitsForTheServerCanBeNeitherSetNorTakenDown() async throws {
        try await withPins { board, held in
            let id = held[0]
            try await eventually { board.offered(id) == .pin }
            let hold = try await board.proof.holdPin(server: .primary, channel: 0, messageId: id)
            let pinning = Task { try await board.pins.setPinned(true, id) }
            try await hold.started()
            #expect(board.pins.holds(id) == nil && board.offered(id) == nil)
            // Nothing: it would undo what is about to happen.
            #expect(try await !board.pins.setPinned(false, id))
            hold.release()
            #expect(try await pinning.value)
            #expect(board.offered(id) == .unpin)
            // As when somebody else was quicker than an open menu.
            #expect(try await !board.pins.setPinned(true, id))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedChangeIsToldAndLeavesThePinsAsTheyAre() async throws {
        try await withPins { board, held in
            try await board.pins.setPinned(true, held[0])
            #expect(try await board.proof.deleteMessage(server: .primary, id: held[1]))
            await #expect(throws: (any Error).self) {
                try await board.pins.setPinned(true, held[1])
            }
            #expect(board.ids == [held[0]] && board.pins.holds(held[1]) == false)
        }
    }

    /// The server names no channel when it tells of a pin.
    @Test(.timeLimit(.minutes(1)))
    func aPinnedMessageThatIsNotOnThisDeviceArrivesWhenThePinsAreRead() async throws {
        try await withPins { board, held in
            let old = try board.proof.messageIds(server: .primary, channel: 0)[2]
            #expect(!held.contains(old))
            try await board.proof.setPinned(server: .primary, messageId: old, isPinned: true)
            try await eventually {
                await board.pins.refresh()
                return board.ids == [old]
            }
            #expect(board.pins.messages?.first?.text[.inCard].blocks.isEmpty == false)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anotherConnectionReadsThemAgain() async throws {
        try await withPins { board, held in
            try await board.pins.setPinned(true, held[0])
            try await board.proof.setGatewayAvailable(server: .primary, available: false)
            try await board.proof.disconnectGateway(server: .primary)
            try await eventually { board.ids == nil }
            await board.pins.refresh()
            #expect(board.pins.hasFailed)
            // Chosen in a menu that was open already. The server can still be asked.
            #expect(try await board.pins.setPinned(false, held[0]))

            try await board.proof.setPinned(server: .primary, messageId: held[1], isPinned: true)
            try await board.proof.setGatewayAvailable(server: .primary, available: true)
            try board.session.reconnect()
            try await eventually { board.ids == [held[1]] }
            #expect(!board.pins.hasFailed)
        }
    }
}
