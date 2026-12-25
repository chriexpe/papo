import Foundation
import Observation
import PapoFFI
import Synchronization
import Testing

@testable import PapoModel

@MainActor
@Suite struct ConversationWindowTests {
    /// A message of the first channel that its first page holds.
    private func fifthNewest(_ proof: FfiProductionProof) throws -> String {
        let all = try proof.messageIds(server: .primary, channel: 0)
        return all[all.count - 5]
    }

    @Test(.timeLimit(.minutes(1)))
    func scrollingUpLoadsTheWholeHistoryWithoutBeingAsked() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let all = try proof.messageIds(server: .primary, channel: 0)
            try await session.withDrawnConversation(channel) { window, screen in
                #expect(window.isLive)
                #expect(window.timeline.messageIds.count < all.count)
                screen.scroll(to: .oldest)
                try await eventually {
                    window.timeline.messageIds == all && window.history.older == .exhausted
                }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aListThatIsHeldStillCallsForNothingMoreUntilItDraws() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withConversation(channelId: channel, at: .newest, config: .test) {
                window in
                let following = Task { try await window.follow() }
                try await eventually { window.timeline.messageIds.count == 20 }
                let held = try #require(window.timeline.image)
                window.rowsShown(0..<10, seen: [], of: held)
                try await eventually {
                    window.timeline.messageIds.count == 40 && window.history.older == .idle
                }
                try await Task.sleep(for: .milliseconds(200))
                #expect(window.timeline.messageIds.count == 40)

                window.rowsShown(0..<10, seen: [], of: try #require(window.timeline.image))
                try await eventually { window.timeline.messageIds.count == 60 }
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aGapWithoutAConnectionIsAskedForOnce() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { _, _ in }
            try await proof.setGatewayAvailable(server: .primary, available: false)
            try await proof.disconnectGateway(server: .primary)
            try await session.withDrawnConversation(channel) { window, _ in
                try await eventually {
                    window.timeline.image?.rows.contains { row in
                        if case .gap = row.id { true } else { false }
                    } == true
                }
                try await Task.sleep(for: .milliseconds(200))
                // Asking for it draws rows with and without its loading row, hundreds a second if
                // each drawing asked again.
                let image = try #require(window.timeline.image)
                #expect(image.revision < 20)
                // Newer messages may be missing, which is no hole in what the reader sees.
                let gaps = image.rows.compactMap { row in
                    if case .gap(let gap) = row.id { gap } else { nil }
                }
                #expect(gaps.map { window.notice(at: $0, isOnline: false) } == [.none])
                #expect(!window.showsLoading(.newer))
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func seeingTheNewestMessagesMarksTheChannelRead() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let list = ChannelList()
            let listing = Task { try await list.follow(session) }
            @MainActor func isUnread() -> Bool? {
                list.channels.first { $0.id == channel }?.badges?.hasUnread
            }

            try await session.withDrawnConversation(channel) { window, screen in
                screen.scroll(to: .oldest)
                let new = try await proof.publishMessages(server: .primary, channel: 0, count: 3)
                try await eventually { window.timeline.messageIds.last == new.last }
                try await eventually { isUnread() == true }
                // At once after another report, so that the newest messages are reported from rows
                // that the first report made old.
                screen.scroll(to: .oldest)
                screen.scroll(to: .newest)
                try await eventually { isUnread() == false }
            }
            listing.cancel()
            try await listing.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnsentMessageOnScreenDoesNotKeepTheOthersUnread() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let list = ChannelList()
            let listing = Task { try await list.follow(session) }
            @MainActor func isUnread() -> Bool? {
                list.channels.first { $0.id == channel }?.badges?.hasUnread
            }

            try await session.withDrawnConversation(channel) { window, screen in
                screen.scroll(to: .oldest)
                // The server has no such message to answer.
                let composer = try Composer(session: session, channelId: channel)
                composer.editText { $0.edit(to: "to nobody") }
                composer.reply(to: .init(messageId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab"))
                composer.send()
                try await eventually {
                    window.timeline.image?.rows.last?.message?.pending?.resending == .safe
                }
                let new = try await proof.publishMessages(server: .primary, channel: 0, count: 2)
                try await eventually {
                    window.timeline.messageIds.contains(new[1]) && isUnread() == true
                }
                screen.scroll(to: .newest)
                try await eventually { isUnread() == false }
            }
            listing.cancel()
            try await listing.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func scrollingAlongDoesNotRedrawWhatShowsTheHistory() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, screen in
                screen.scroll(to: .oldest)
                try await eventually { window.history.older == .exhausted }
                let isChanged = Mutex(false)
                withObservationTracking {
                    _ = window.history
                } onChange: {
                    isChanged.withLock { $0 = true }
                }
                for _ in 0..<5 {
                    screen.scroll(to: .newest)
                    screen.scroll(to: .oldest)
                }
                #expect(!isChanged.withLock { $0 })
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theWindowStopsBeingFollowedOnceItCloses() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withConversation(channelId: channel, config: .test) { window in
                let following = Task { try await window.follow() }
                try await eventually { !window.timeline.messageIds.isEmpty }
                try await session.auth().logout()
                try await following.value
                #expect(window.timeline.closedReason != nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aWindowThatClosedBeforeItWasFollowedSaysSo() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withConversation(channelId: channel, config: .test) { window in
                try await session.auth().logout()
                try? await window.follow()
                #expect(window.timeline.closedReason != nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["America/Sao_Paulo", "GMT-0300"])
    func aConversationOpensInAnyZoneTheDeviceMayHave(_ identifier: String) async throws {
        let zone = try #require(TimeZone(identifier: identifier))
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let config = FfiTimelineConfig(
                pageSize: 20, subscriberCapacity: 8, timeZone: FfiTimeZone(zone))
            try await session.withConversation(channelId: channel, config: config) { window in
                #expect(window.isLive)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationOpensAlthoughItsConnectionIsReplacedMeanwhile() async throws {
        try await withProofServer { proof, session in
            // The SDK loads the first two channels by itself, as they have unread messages. This
            // one has none, so its first page is asked for by whoever opens it.
            let channel = proof.channelIds(server: .primary)[2]
            let firstPage = try await proof.holdHistory(server: .primary, channel: 2)
            let connection = session.generation()
            var isOpen = false
            let opening = Task {
                try await session.withConversation(channelId: channel, config: .test) { window in
                    isOpen = true
                    return window.isLive
                }
            }
            try await firstPage.started()
            #expect(!isOpen)
            try await proof.disconnectGateway(server: .primary)
            try await eventually { session.generation() != connection }
            firstPage.release()
            #expect(try await opening.value)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationReopensWhereItWasLeft() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let place = FfiReadingPosition(
                messageId: try fifthNewest(proof),
                offsetUnits: -12)
            // Only a message this device already has can be a place to come back to.
            try await session.withDrawnConversation(channel) { _, _ in }
            try await session.saveReadingPosition(channelId: channel, position: place)
            try await session.withDrawnConversation(channel) { window, _ in
                #expect(window.anchor == place)
                #expect(window.timeline.messageIds.contains(place.messageId))
            }
            try await session.withDrawnConversation(channel, at: .newest) { window, _ in
                #expect(window.anchor == nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPlaceWhoseMessageIsGoneOpensAtTheNewest() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let left = try fifthNewest(proof)
            try await session.withDrawnConversation(channel) { window, _ in
                try await session.saveReadingPosition(
                    channelId: channel,
                    position: FfiReadingPosition(messageId: left, offsetUnits: 0))
                #expect(try await proof.deleteMessage(server: .primary, id: left))
                try await eventually { !window.timeline.messageIds.contains(left) }
            }
            try await session.withDrawnConversation(channel) { window, _ in
                #expect(window.isLive)
                #expect(window.anchor == nil)
            }
        }
    }
}
