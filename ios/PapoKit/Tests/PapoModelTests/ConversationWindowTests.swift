import PapoFFI
import Testing

@testable import PapoModel

/// Stands in for the list on screen: it shows a few rows and says so.
@MainActor
private struct Screen {
    let window: ConversationWindow

    /// Shows up to ten rows ending at the oldest, or at the newest.
    func show(oldest: Bool) {
        guard let image = window.timeline.image else { return }
        let ids = image.rows.map(\.rowID)
        let shown = oldest ? Array(ids.prefix(10)) : Array(ids.suffix(10))
        let seen = shown.compactMap { if case .message(let id) = $0 { id } else { nil } }
        window.rowsShown(shown, seen: seen, in: image)
    }
}

@MainActor
@Suite struct ConversationWindowTests {
    private func withWindow(
        _ session: FfiSession, _ channel: String, at place: ConversationPlace = .lastRead,
        body: @MainActor (ConversationWindow) async throws -> Void
    ) async throws {
        try await session.withConversation(channelId: channel, at: place, config: .test) {
            window in
            let following = Task { try await window.follow() }
            try await eventually { !window.timeline.messageIds.isEmpty }
            try await body(window)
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
            try await withWindow(session, channel) { window in
                #expect(window.isLive)
                #expect(window.timeline.messageIds.count < all.count)
                try await eventually {
                    Screen(window: window).show(oldest: true)
                    return window.timeline.messageIds == all && window.history.older == .exhausted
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

            try await withWindow(session, channel) { window in
                _ = try await proof.publishMessages(server: .primary, channel: 0, count: 3)
                try await eventually { isUnread() == true }
                try await eventually {
                    Screen(window: window).show(oldest: false)
                    return isUnread() == false
                }
            }
            listing.cancel()
            try await listing.value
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
            try await withWindow(session, channel) { _ in }
            try await session.saveReadingPosition(channelId: channel, position: place)
            try await withWindow(session, channel) { window in
                #expect(window.anchor == place)
                #expect(window.timeline.messageIds.contains(place.messageId))
            }
            try await withWindow(session, channel, at: .newest) { window in
                #expect(window.anchor == nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPlaceWhoseMessageIsGoneOpensAtTheNewest() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let left = try fifthNewest(proof)
            try await withWindow(session, channel) { window in
                try await session.saveReadingPosition(
                    channelId: channel,
                    position: FfiReadingPosition(messageId: left, offsetUnits: 0))
                #expect(try await proof.deleteMessage(server: .primary, id: left))
                try await eventually { !window.timeline.messageIds.contains(left) }
            }
            try await withWindow(session, channel) { window in
                #expect(window.isLive)
                #expect(window.anchor == nil)
            }
        }
    }
}
