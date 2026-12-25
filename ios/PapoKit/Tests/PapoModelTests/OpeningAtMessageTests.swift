import PapoFFI
import Testing

@testable import PapoModel

/// A conversation that is opened for one of its messages, as from a notification.
// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct OpeningAtMessageTests {
    @Test(.timeLimit(.minutes(1)))
    func aMessageAmongTheNewestIsLitThereAndNewOnesFollow() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            // The newest page has the last 20 of 80, and the list shows the last ten of those at first.
            let message = try proof.messageIds(server: .primary, channel: 0)[62]
            try await withVisit(session, channel, at: .ifHere(message)) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .message(message))
                #expect(visit.lit == message && !visit.isAtNewest)
                #expect(visit.stage?.window.isLive == true)
                #expect(visit.failedJourney == nil)
                #expect(visit.wayDown == .newest)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageFarBackOnThisDeviceIsFound() async throws {
        // A window that follows the newest messages reaches back twenty pages.
        try await withProofServer(messages: 450) { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let all = try proof.messageIds(server: .primary, channel: 0)
            try await session.withDrawnConversation(channel) { window, screen in
                screen.scroll(to: .oldest)
                try await eventually { window.timeline.messageIds.first == all.first }
            }
            try await withVisit(session, channel, at: .ifHere(all[5])) { visit, screen in
                try await eventually { screen.place == .at(.message(all[5])) }
                #expect(visit.lit == all[5])
                #expect(visit.stage?.window.isLive == false)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageThatIsNotFoundLeadsToTheNewestOne() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let unknown = "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab"
            try await withVisit(session, channel, at: .ifHere(unknown)) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .newest)
                #expect(visit.isAtNewest && visit.lit == nil && visit.failedJourney == nil)
            }
        }
    }

    /// Opens the conversation for a message that came while there was no connection. `comeBack` ends
    /// that, and returns once this device has another message that came after it.
    private func withMissedMessage(
        _ body:
            @MainActor (
                _ visit: ConversationVisit, _ screen: VisitScreen, _ message: String,
                _ comeBack: @MainActor () async throws -> Void
            ) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { _, _ in }
            let before = session.generation()
            try await proof.setGatewayAvailable(server: .primary, available: false)
            try await proof.disconnectGateway(server: .primary)
            try await eventually { session.generation() != before }
            let missed = try await proof.publishMessages(server: .primary, channel: 0, count: 18)
            try await withVisit(session, channel, at: .ifHere(missed[2])) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .newest && visit.lit == nil)
                try await body(visit, screen, missed[2]) {
                    try await proof.setGatewayAvailable(server: .primary, available: true)
                    try session.reconnect()
                    try await session.online()
                    let last = try await proof.publishMessages(
                        server: .primary, channel: 0, count: 1)
                    try await eventually {
                        visit.stage?.window.timeline.messageIds.last == last.first
                    }
                }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageThatThisDeviceMissedIsReachedOnceThereIsAConnection() async throws {
        try await withMissedMessage { visit, screen, message, comeBack in
            try await comeBack()
            try await eventually { screen.place == .at(.message(message)) }
            #expect(visit.lit == message && !visit.isAtNewest)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aReaderWhoMovedOnMeanwhileIsNotLedToTheMessage() async throws {
        try await withMissedMessage { visit, screen, message, comeBack in
            screen.scroll(to: .oldest)
            // Nor by the connection after that, which leaves time for being led there.
            for _ in 1...2 { try await comeBack() }
            #expect(visit.stage?.window.timeline.messageIds.contains(message) == true)
            #expect(screen.place == .oldest && visit.lit == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aReaderWhoLeavesBeforeItOpenedComesBackToTheMessage() async throws {
        try await withProof { proof in
            let channel = proof.channelIds(server: .primary)[0]
            let message = try proof.messageIds(server: .primary, channel: 0)[62]
            let account = try await proof.login(server: .primary).account()
            try await proof.client().shutDown()
            try await proof.setGatewayAvailable(server: .primary, available: false)
            let client = try await proof.reopened()
            try await eventually { (try? client.session(account: account)) != nil }
            let session = try client.session(account: account)
            let visit = ConversationVisit(
                session: session, channelId: channel, at: .ifHere(message), config: .test)

            let first = Task { await visit.stay() }
            try await Task.sleep(for: .milliseconds(100))
            #expect(visit.stage == nil)
            first.cancel()
            await first.value

            let second = Task { await visit.stay() }
            try await proof.setGatewayAvailable(server: .primary, available: true)
            try session.reconnect()
            try await eventually { visit.stage != nil }
            #expect(visit.stage?.opening == .message(message) && visit.lit == message)
            second.cancel()
            await second.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPageThatIsBackGoesOnWhereItsReaderIsNow() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let message = try proof.messageIds(server: .primary, channel: 0)[62]
            let visit = ConversationVisit(
                session: session, channelId: channel, at: .ifHere(message), config: .test)
            let screen = VisitScreen(visit)
            let drawing = Task { await screen.run() }
            defer { drawing.cancel() }
            let first = Task { await visit.stay() }
            try await eventually { screen.hasDrawn }
            let window = try #require(visit.stage?.window)
            screen.scroll(to: .at(.newest))
            #expect(visit.isAtNewest)
            first.cancel()
            await first.value

            let second = Task { await visit.stay() }
            try await eventually { visit.stage.map { $0.window !== window } ?? false }
            #expect(visit.stage?.opening == .newest && visit.lit == nil)
            second.cancel()
            await second.value
        }
    }
}
