import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct ConversationVisitTests {
    /// A visit to the first channel, once its messages show.
    private func withMessages(
        isWatched: Bool = true,
        body:
            @MainActor (FfiProductionProof, FfiSession, ConversationVisit, VisitScreen)
            async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await withVisit(session, channel, isWatched: isWatched) { visit, screen in
                try await eventually { screen.hasDrawn }
                try await body(proof, session, visit, screen)
            }
        }
    }

    /// As `withMessages`, with the whole history on this device and only its newest page in the
    /// window.
    private func withFarHistory(
        body: @MainActor (ConversationVisit, VisitScreen, [String]) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let all = try proof.messageIds(server: .primary, channel: 0)
            try await session.withDrawnConversation(channel) { window, screen in
                screen.scroll(to: .oldest)
                try await eventually { window.timeline.messageIds == all }
            }
            try await withVisit(session, channel) { visit, screen in
                try await eventually { screen.hasDrawn }
                try await body(visit, screen, all)
            }
        }
    }

    // MARK: Opening

    @Test(.timeLimit(.minutes(1)))
    func aVisitOpensAtTheNewestMessage() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await withVisit(session, channel) { visit, _ in
                #expect(visit.content(during: nil, isListed: true) == .opening)
                try await eventually { visit.content(during: nil, isListed: true) == .messages }
                let last = try proof.messageIds(server: .primary, channel: 0).last
                #expect(visit.stage?.window.timeline.messageIds.last == last)
                #expect(visit.stage?.opening == .newest)
                #expect(visit.isAtNewest && visit.wayDown == nil && !visit.isBehind)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationWithoutMessagesSaysSoUntilTheFirstArrives() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[2]
            try await withVisit(session, channel) { visit, _ in
                try await eventually { visit.content(during: nil, isListed: true) == .empty }
                _ = try await proof.publishMessages(server: .primary, channel: 2, count: 1)
                try await eventually { visit.content(during: nil, isListed: true) == .messages }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChannelThatTheAccountDoesNotHaveIsClosed() async throws {
        try await withProofServer { _, session in
            try await withVisit(session, "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab") { visit, _ in
                try await Task.sleep(for: .milliseconds(200))
                #expect(visit.content(during: nil, isListed: true) == .opening)
                #expect(visit.content(during: nil, isListed: false) == .closed(.notFound))
                #expect(!FfiHistoryClosedReason.notFound.mayPass)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutAConnectionAConversationWaitsAndThenOpens() async throws {
        try await withProof { proof in
            let channel = proof.channelIds(server: .primary)[0]
            let account = try await proof.login(server: .primary).account()
            try await proof.client().shutDown()
            try await proof.setGatewayAvailable(server: .primary, available: false)
            let client = try await proof.reopened()
            try await eventually { (try? client.session(account: account)) != nil }

            try await withVisit(try client.session(account: account), channel) { visit, _ in
                try await Task.sleep(for: .milliseconds(200))
                #expect(visit.content(during: .offline, isListed: true) == .unreachable)
                #expect(visit.content(during: .reconnecting, isListed: true) == .opening)
                try await proof.setGatewayAvailable(server: .primary, available: true)
                try client.session(account: account).reconnect()
                try await eventually { visit.content(during: nil, isListed: true) == .messages }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPageThatWasHiddenGoesOnWhereItsReaderWas() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let visit = ConversationVisit(session: session, channelId: channel, config: .test)
            let screen = VisitScreen(visit)
            let drawing = Task { await screen.run() }
            defer { drawing.cancel() }
            let first = Task { await visit.stay() }
            try await eventually { screen.hasDrawn && visit.isAtNewest }
            let window = try #require(visit.stage?.window)
            let place = ListPlace.message(window.timeline.messageIds[3])
            screen.scroll(to: .at(place))
            first.cancel()
            await first.value

            let second = Task { await visit.stay() }
            try await eventually { visit.stage.map { $0.window !== window } ?? false }
            #expect(visit.stage?.opening == place && visit.lit == nil)
            second.cancel()
            await second.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aHiddenPageWhosePlaceIsGoneOpensAtTheNewestMessage() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let visit = ConversationVisit(session: session, channelId: channel, config: .test)
            let screen = VisitScreen(visit)
            let drawing = Task { await screen.run() }
            defer { drawing.cancel() }
            let first = Task { await visit.stay() }
            try await eventually { screen.hasDrawn && visit.isAtNewest }
            let window = try #require(visit.stage?.window)
            let gone = window.timeline.messageIds[3]
            screen.scroll(to: .at(.message(gone)))
            // What the list drew last is where its reader was, whatever became of it since.
            drawing.cancel()
            await drawing.value
            #expect(try await proof.deleteMessage(server: .primary, id: gone))
            try await eventually { !window.timeline.messageIds.contains(gone) }
            first.cancel()
            await first.value

            let second = Task { await visit.stay() }
            try await eventually { visit.stage.map { $0.window !== window } ?? false }
            #expect(visit.stage?.opening == .newest)
            #expect(visit.stage?.window.isLive == true)
            second.cancel()
            await second.value
        }
    }

    // MARK: Jumps

    @Test(.timeLimit(.minutes(1)))
    func aJumpToAMessageOfTheWindowMovesTheList() async throws {
        try await withMessages { _, _, visit, screen in
            let stage = try #require(visit.stage)
            let id = try #require(stage.window.timeline.messageIds.first)
            visit.goToOriginal(id)
            #expect(visit.move?.place == .message(id) && visit.lit == id)
            #expect(visit.journey == nil)
            try await eventually { screen.place == .at(.message(id)) }
            #expect(visit.stage?.window === stage.window)
            try await eventually { visit.lit == nil }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFarJumpKeepsTheMessagesUntilTheOthersAreThere() async throws {
        try await withFarHistory { visit, screen, all in
            visit.goToOriginal(all[5])
            #expect(visit.journey == .original)
            #expect(visit.content(during: nil, isListed: true) == .messages)
            try await eventually { visit.stage?.window.isLive == false }
            #expect(visit.journey == nil && visit.lit == all[5])
            #expect(visit.stage?.opening == .message(all[5]))
            try await eventually { screen.place == .at(.message(all[5])) && !visit.isAtNewest }

            #expect(visit.wayDown == .newest)
            visit.goDown()
            try await eventually { visit.stage?.window.isLive == true && visit.isAtNewest }
            #expect(!screen.wasEverEmpty)
        }
    }

    /// Unlike the original of a reply, whose place in the history is known only here.
    @Test(.timeLimit(.minutes(1)))
    func aPinnedMessageIsFoundInHistoryThatIsNotOnThisDevice() async throws {
        try await withMessages { proof, session, visit, screen in
            let far = try proof.messageIds(server: .primary, channel: 0)[5]
            #expect(visit.stage?.window.timeline.messageIds.contains(far) == false)
            try await proof.setPinned(server: .primary, messageId: far, isPinned: true)
            let pins = PinnedMessages(
                of: OpenAccount(session), channelId: proof.channelIds(server: .primary)[0])
            let following = Task { try await pins.follow() }
            try await eventually { pins.messages?.isEmpty == false }

            visit.goToPinned(try #require(pins.messages?.first))
            #expect(visit.journey == .pinned)
            try await eventually { screen.place == .at(.message(far)) }
            #expect(visit.lit == far && !visit.isAtNewest)
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPinnedMessageOpensWhileTheNewestOnesAreStillOnTheirWay() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let far = try proof.messageIds(server: .primary, channel: 0)[5]
            try await proof.setPinned(server: .primary, messageId: far, isPinned: true)
            let pins = PinnedMessages(of: OpenAccount(session), channelId: channel)
            let following = Task { try await pins.follow() }
            try await eventually { pins.messages?.isEmpty == false }

            try await withVisit(session, channel) { visit, screen in
                // The visit starts to open.
                await Task.yield()
                #expect(visit.stage == nil)
                visit.goToPinned(try #require(pins.messages?.first))
                try await eventually { screen.place == .at(.message(far)) }
                #expect(visit.stage?.opening == .message(far) && visit.lit == far)
            }
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func readingOnFromAFarPlaceLeadsBackToTheLiveMessages() async throws {
        try await withFarHistory { visit, screen, all in
            visit.goToOriginal(all[60])
            try await eventually { screen.place == .at(.message(all[60])) }
            screen.scroll(to: .at(.newest))
            try await eventually { visit.stage?.window.isLive == true && visit.isAtNewest }
            #expect(visit.failedJourney == nil && !screen.wasEverEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aJumpToAMessageThatIsNotHereFailsAndLeavesTheReaderAlone() async throws {
        try await withMessages { _, _, visit, _ in
            let stage = try #require(visit.stage)
            visit.goToOriginal("0b6f5f8e-2a3c-4d1e-9f00-1234567890ab")
            try await eventually { visit.failedJourney == .original }
            #expect(visit.journey == nil && visit.stage?.window === stage.window)
            #expect(visit.content(during: nil, isListed: true) == .messages)
            visit.forgetFailedJourney()
            #expect(visit.failedJourney == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aJumpThatWasCalledOffChangesNothing() async throws {
        try await withFarHistory { visit, screen, all in
            let stage = try #require(visit.stage)
            visit.goToOriginal(all[5])
            visit.cancelJourney()
            #expect(visit.journey == nil)
            try await Task.sleep(for: .milliseconds(200))
            #expect(visit.stage?.window === stage.window && visit.failedJourney == nil)
            #expect(visit.lit == nil && screen.place == .at(.newest))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func goingToTheNewestMessageCallsOffAJump() async throws {
        try await withFarHistory { visit, screen, all in
            let stage = try #require(visit.stage)
            #expect(visit.isAtNewest)
            visit.goToOriginal(all[5])
            visit.goToNewest()
            #expect(visit.journey == nil)
            try await Task.sleep(for: .milliseconds(200))
            #expect(visit.stage?.window === stage.window && screen.place == .at(.newest))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theHourglassLeadsToTheOldestSkippedMessage() async throws {
        try await withProof { proof in
            let channel = proof.channelIds(server: .primary)[0]
            let account = try await readAndClose(proof, channel)
            // Many more than the 400 the SDK reads by itself and a page or two from the window.
            let new = try await proof.publishMessages(server: .primary, channel: 0, count: 900)
            let client = try await proof.reopened()
            try await eventually { (try? client.session(account: account)) != nil }

            try await withVisit(try client.session(account: account), channel) { visit, screen in
                try await eventually { visit.isBehind }
                #expect(visit.skippedShare == nil, "how many is not known yet")
                visit.goToOldestSkipped()
                try await eventually { screen.place == .at(.message(new[0])) }
                #expect(visit.lit == new[0] && visit.isBehind && visit.journey == nil)
                #expect(visit.failedJourney == nil && !screen.wasEverEmpty)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theHourglassDrainsAsTheSkippedMessagesAreRead() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await readUpToANewMessage(proof, session, channel)
            let new = try await proof.publishMessages(server: .primary, channel: 0, count: 18)
            // One that arrives while a conversation is open is new there, not skipped.
            try await withVisit(session, channel, isWatched: false) { visit, _ in
                try await eventually { visit.stage?.window.timeline.messageIds.last == new.last }
            }
            try await withVisit(session, channel) { visit, screen in
                try await eventually { visit.skippedShare == 1 }
                #expect(visit.newLine == new[0] && visit.wayDown == .clearsCatchUp)
                screen.scroll(to: .at(.message(new[4])))
                try await eventually { visit.skippedShare.map { $0 < 1 } ?? false }
                visit.goToOldestSkipped()
                // The share follows a moment after.
                try await eventually { !visit.isBehind && visit.skippedShare == nil }
                #expect(visit.lit == new[0])
            }
        }
    }

    // MARK: New messages

    /// Reads the first channel, so that what arrives after this is new.
    private func readUpToANewMessage(
        _ proof: FfiProductionProof, _ session: FfiSession, _ channel: String
    ) async throws {
        try await session.online()
        let list = ChannelList()
        let listing = Task { try await list.follow(session) }
        try await withVisit(session, channel) { visit, screen in
            try await eventually { screen.hasDrawn }
            screen.scroll(to: .oldest)
            _ = try await proof.publishMessages(server: .primary, channel: 0, count: 1)
            @MainActor func isUnread() -> Bool? {
                list.channels.first { $0.id == channel }?.badges?.hasUnread
            }
            try await eventually { isUnread() == true }
            screen.scroll(to: .at(.newest))
            try await eventually { isUnread() == false }
        }
        listing.cancel()
        try await listing.value
    }

    /// Reads the first channel and closes the app. Nothing may hold its profile once this returns.
    private func readAndClose(
        _ proof: FfiProductionProof, _ channel: String
    ) async throws -> FfiAccountId {
        let session = try await proof.login(server: .primary)
        try await readUpToANewMessage(proof, session, channel)
        try await proof.client().shutDown()
        return session.account()
    }

    @Test(.timeLimit(.minutes(1)))
    func theWayDownLeadsToTheFirstNewMessageAndThenToTheNewest() async throws {
        try await withMessages { proof, _, visit, screen in
            screen.scroll(to: .oldest)
            #expect(visit.wayDown == .newest)
            let new = try await proof.publishMessages(server: .primary, channel: 0, count: 15)
            @MainActor func leadsToFirstNew() -> Bool {
                if case .firstNew(let cursor) = visit.wayDown { cursor.id == new[0] } else { false }
            }
            try await eventually {
                leadsToFirstNew() && visit.stage?.window.timeline.messageIds.last == new.last
            }
            visit.goDown()
            #expect(visit.wayDown == .newest, "it led there already")
            screen.scroll(to: .oldest)
            #expect(leadsToFirstNew(), "the reader moved on by hand")

            visit.goDown()
            try await eventually { screen.place == .at(.message(new[0])) }
            visit.goDown()
            try await eventually { visit.isAtNewest }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theLineStaysAboveTheFirstMessageThatArrivedUnseen() async throws {
        try await withMessages { proof, _, visit, screen in
            try await eventually { visit.isAtNewest }
            let opened = visit.newLine
            _ = try await proof.publishMessages(server: .primary, channel: 0, count: 1)
            try await Task.sleep(for: .milliseconds(200))
            #expect(visit.newLine == opened, "it was seen as it came")
        }
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await readUpToANewMessage(proof, session, channel)
            try await withVisit(session, channel) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.newLine == nil)
                screen.scroll(to: .oldest)
                let new = try await proof.publishMessages(server: .primary, channel: 0, count: 3)
                try await eventually { visit.newLine == new[0] }
                screen.scroll(to: .at(.newest))
                try await eventually { visit.isAtNewest }
                _ = try await proof.publishMessages(server: .primary, channel: 0, count: 1)
                try await Task.sleep(for: .milliseconds(200))
                #expect(visit.newLine == new[0], "it is held for the whole visit")
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nothingIsReadWhileTheMessagesAreCovered() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await readUpToANewMessage(proof, session, channel)
            let list = ChannelList()
            let listing = Task { try await list.follow(session) }
            @MainActor func isUnread() -> Bool? {
                list.channels.first { $0.id == channel }?.badges?.hasUnread
            }
            try await withVisit(session, channel, isWatched: false) { visit, _ in
                let new = try await proof.publishMessages(server: .primary, channel: 0, count: 2)
                try await eventually {
                    visit.stage?.window.timeline.messageIds.last == new.last && isUnread() == true
                }
                try await Task.sleep(for: .milliseconds(200))
                #expect(isUnread() == true)
                visit.isWatched = true
                try await eventually { isUnread() == false }
            }
            listing.cancel()
            try await listing.value
        }
    }
}
