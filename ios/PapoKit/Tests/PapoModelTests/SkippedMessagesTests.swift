import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct SkippedMessagesTests {
    /// Reads the first channel up to a new message, and waits until the SDK counts it as read:
    /// only what comes after a known place can be skipped.
    private func readEverything(
        _ proof: FfiProductionProof, _ session: FfiSession, _ channel: String
    ) async throws {
        let list = ChannelList()
        let listing = Task { try await list.follow(session) }
        @MainActor func isUnread() -> Bool? {
            list.channels.first { $0.id == channel }?.badges?.hasUnread
        }
        try await session.withDrawnConversation(channel) { window, screen in
            screen.scroll(to: .oldest)
            let new = try await proof.publishMessages(server: .primary, channel: 0, count: 1)
            try await eventually { window.timeline.messageIds.last == new.last }
            try await eventually { isUnread() == true }
            screen.scroll(to: .newest)
            try await eventually { isUnread() == false }
        }
        listing.cancel()
        try await listing.value
    }

    /// Reads everything, then has `count` more messages arrive that nobody sees.
    private func arriveUnseen(
        _ count: UInt32, _ proof: FfiProductionProof, _ session: FfiSession, _ channel: String
    ) async throws -> [String] {
        try await readEverything(proof, session, channel)
        let new = try await proof.publishMessages(server: .primary, channel: 0, count: count)
        // One that arrives while a window is open is new there, not skipped.
        try await session.withConversation(channelId: channel, at: .newest, config: .test) {
            window in
            let following = Task { try await window.follow() }
            try await eventually { window.timeline.messageIds.last == new.last }
            following.cancel()
            try await following.value
        }
        return new
    }

    /// Opens the channel on its newest messages after `count` arrived unseen, which skips most.
    private func withSkipped(
        _ count: UInt32,
        body: @MainActor (ConversationWindow, DrawnScreen, [String]) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let new = try await arriveUnseen(count, proof, session, channel)
            try await session.withDrawnConversation(channel, at: .newest) { window, screen in
                try await eventually { window.reading?.catchUp != nil }
                try await body(window, screen, new)
            }
        }
    }

    /// Reads everything and closes the app. Nothing may hold its profile once this returns.
    private func readAndClose(_ proof: FfiProductionProof, channel: String) async throws
        -> FfiAccountId
    {
        let session = try await proof.login(server: .primary)
        try await session.online()
        try await readEverything(proof, session, channel)
        try await proof.client().shutDown()
        return session.account()
    }

    @Test(.timeLimit(.minutes(1)))
    func markingTheChannelAsReadForgetsWhatWasSkipped() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            _ = try await arriveUnseen(40, proof, session, channel)
            try await OpenAccount(session).markRead(channelId: channel)
            try await session.withDrawnConversation(channel, at: .newest) { window, _ in
                try await eventually { window.reading != nil }
                #expect(window.reading?.catchUp == nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatWasSkippedGetsLessAsItIsRead() async throws {
        try await withSkipped(18) { window, screen, new in
            try await eventually { window.catchUp?.remaining == 8 }
            #expect(window.catchUp?.above == 1)
            #expect(window.oldestSkipped == new.first)
            #expect(window.wayDown(atNewest: true, sawFirstNew: false) == .clearsCatchUp)

            screen.scroll(to: .message(new[0]))
            try await eventually { window.reading?.catchUp == nil }
            #expect(window.catchUp == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theOldestSkippedMessageIsFoundAlthoughHistoryIsMissing() async throws {
        try await withProof { proof in
            let channel = proof.channelIds(server: .primary)[0]
            let account = try await readAndClose(proof, channel: channel)
            // Many more than the 400 the SDK reads by itself and a page or two from the window.
            let new = try await proof.publishMessages(server: .primary, channel: 0, count: 900)
            let client = try await proof.reopened()
            try await eventually { (try? client.session(account: account)) != nil }
            let session = try client.session(account: account)
            try await session.online()

            try await session.withDrawnConversation(channel, at: .newest) { window, _ in
                try await eventually { window.reading?.catchUp != nil }
                #expect(window.catchUp?.above == 1)
                #expect(window.catchUp?.remaining == nil, "how many is not known yet")
                let place = try await window.findOldestSkipped()
                #expect(place == .messageId(new[0]))
                try await session.withDrawnConversation(channel, at: try #require(place)) {
                    found, _ in
                    #expect(found.timeline.messageIds.contains(new[0]))
                }
            }
        }
    }

    /// Goes to a message while something covers the others: the search with the keyboard up, or a
    /// panel. Both go in the same step, before the list has moved. It may even tell once more what it
    /// shows where it still is, now with room for eight rows.
    private func jump(
        to messageId: String, from visit: ConversationVisit, on screen: VisitScreen
    ) {
        visit.isWatched = false
        screen.rowsThatFit = 6
        visit.goToOriginal(messageId)
        screen.rowsThatFit = 8
        visit.isWatched = true
    }

    @Test(.timeLimit(.minutes(1)))
    func aJumpBackFromUnderAPanelReadsNothingOnTheWay() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let new = try await arriveUnseen(24, proof, session, channel)
            try await withVisit(session, channel) { visit, screen in
                try await eventually { visit.stage?.window.catchUp?.remaining == 14 }
                let window = try #require(visit.stage?.window)
                let all = window.timeline.messageIds
                let first = try #require(all.firstIndex(of: new[0]))
                jump(to: all[first - 12], from: visit, on: screen)
                try await eventually { screen.place == .at(.message(all[first - 12])) }

                // Only what shows then is read.
                screen.scroll(to: .at(.message(new[0])))
                try await eventually { window.catchUp?.remaining == 14 - 8 }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aJumpAheadFromUnderAPanelSkipsWhatLiesBetween() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let new = try await arriveUnseen(24, proof, session, channel)
            let old = try proof.messageIds(server: .primary, channel: 0).dropLast(24 + 10).last
            try await withVisit(session, channel, at: .ifHere(try #require(old))) {
                visit, screen in
                try await eventually {
                    screen.hasDrawn && visit.stage?.window.timeline.messageIds.last == new.last
                }
                let window = try #require(visit.stage?.window)
                #expect(window.reading?.catchUp == nil && !visit.isAtNewest)
                jump(to: new[12], from: visit, on: screen)
                try await eventually { window.catchUp?.remaining == 12 }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func clearingForgetsWhatWasSkipped() async throws {
        try await withSkipped(18) { window, _, _ in
            try await window.clearCatchUp()
            try await eventually { window.reading?.catchUp == nil && window.catchUp == nil }
            #expect(window.wayDown(atNewest: true, sawFirstNew: false) == nil)
            #expect(try await window.findOldestSkipped() == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aWindowThatHasNotHeardThatAllWasReadFindsNothing() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            _ = try await arriveUnseen(18, proof, session, channel)
            try await session.withDrawnConversation(channel, at: .newest) { window, _ in
                try await eventually { window.reading?.catchUp != nil }
                try await session.withConversation(channelId: channel, config: .test) { late in
                    let following = Task { try await late.follow() }
                    try await eventually { late.reading?.catchUp != nil }
                    following.cancel()
                    try await following.value

                    try await window.clearCatchUp()
                    #expect(late.reading?.catchUp != nil)
                    #expect(try await late.findOldestSkipped() == nil)
                }
            }
        }
    }
}
