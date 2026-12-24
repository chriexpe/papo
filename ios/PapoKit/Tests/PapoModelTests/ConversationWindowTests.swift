import Foundation
import Observation
import PapoFFI
import Synchronization
import Testing

@testable import PapoModel

/// Stands in for the list on screen: it shows ten rows, and says so once for each image it draws
/// and each time it scrolls, as a real one does.
@MainActor
private final class Screen {
    enum Edge { case oldest, newest }

    private let window: ConversationWindow
    private var edge = Edge.newest
    private var drawnRevision: Int?

    init(_ window: ConversationWindow) {
        self.window = window
    }

    /// Draws every image until the task is cancelled.
    func draw() async {
        while !Task.isCancelled {
            if let image = window.timeline.image, image.revision != drawnRevision {
                show(image)
            }
            await Task.yield()
        }
    }

    func scroll(to edge: Edge) {
        self.edge = edge
        if let image = window.timeline.image { show(image) }
    }

    private func show(_ image: TimelineImage) {
        drawnRevision = image.revision
        let count = image.rows.count
        let shown = edge == .oldest ? 0..<min(10, count) : max(0, count - 10)..<count
        window.rowsShown(shown, seen: image.rows[shown].compactMap(\.message?.id), of: image)
    }
}

@MainActor
@Suite struct ConversationWindowTests {
    private func withWindow(
        _ session: FfiSession, _ channel: String, at place: ConversationPlace = .lastRead,
        body: @MainActor (ConversationWindow, Screen) async throws -> Void
    ) async throws {
        try await session.withConversation(channelId: channel, at: place, config: .test) {
            window in
            let following = Task { try await window.follow() }
            try await eventually { !window.timeline.messageIds.isEmpty }
            let screen = Screen(window)
            let drawing = Task { await screen.draw() }
            try await body(window, screen)
            drawing.cancel()
            await drawing.value
            following.cancel()
            try await following.value
        }
    }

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
            try await withWindow(session, channel) { window, screen in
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
    func seeingTheNewestMessagesMarksTheChannelRead() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let list = ChannelList()
            let listing = Task { try await list.follow(session) }
            @MainActor func isUnread() -> Bool? {
                list.channels.first { $0.id == channel }?.badges?.hasUnread
            }

            try await withWindow(session, channel) { window, screen in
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
    func scrollingAlongDoesNotRedrawWhatShowsTheHistory() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await withWindow(session, channel) { window, screen in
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
    func aConversationReopensWhereItWasLeft() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let place = FfiReadingPosition(
                messageId: try fifthNewest(proof),
                offsetUnits: -12)
            // Only a message this device already has can be a place to come back to.
            try await withWindow(session, channel) { _, _ in }
            try await session.saveReadingPosition(channelId: channel, position: place)
            try await withWindow(session, channel) { window, _ in
                #expect(window.anchor == place)
                #expect(window.timeline.messageIds.contains(place.messageId))
            }
            try await withWindow(session, channel, at: .newest) { window, _ in
                #expect(window.anchor == nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPlaceWhoseMessageIsGoneOpensAtTheNewest() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let left = try fifthNewest(proof)
            try await withWindow(session, channel) { window, _ in
                try await session.saveReadingPosition(
                    channelId: channel,
                    position: FfiReadingPosition(messageId: left, offsetUnits: 0))
                #expect(try await proof.deleteMessage(server: .primary, id: left))
                try await eventually { !window.timeline.messageIds.contains(left) }
            }
            try await withWindow(session, channel) { window, _ in
                #expect(window.isLive)
                #expect(window.anchor == nil)
            }
        }
    }
}
