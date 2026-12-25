//! Which place a reader is at, that it is kept, and that a conversation opens there again.

import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct PlaceKeeperTests {
    /// A day, then two messages and an unsent one: 20, then 100 points each.
    private let rows = [
        RowPlace(index: 0, id: .day(before: "a"), top: 0, bottom: 20),
        RowPlace(index: 1, id: .message("a"), top: 20, bottom: 120),
        RowPlace(index: 2, id: .message("b"), top: 120, bottom: 220),
        RowPlace(index: 3, id: .unsent("c"), top: 220, bottom: 320),
    ]

    @Test func aPlaceIsTheFirstMessageThatShowsAndHowFarDownItBegins() {
        func place(from top: Double, coveredAbove above: Double = 0) -> FfiReadingPosition? {
            FfiReadingPosition(of: rows, visible: top..<top + 100, coveredAbove: above)
        }
        #expect(place(from: 0) == FfiReadingPosition(messageId: "a", offsetUnits: 20))
        #expect(place(from: 60.4) == FfiReadingPosition(messageId: "a", offsetUnits: -40))
        #expect(place(from: 120) == FfiReadingPosition(messageId: "b", offsetUnits: 0))
        // The first message is only under what lies over the list.
        #expect(
            place(from: 90, coveredAbove: 30) == FfiReadingPosition(messageId: "b", offsetUnits: 30)
        )
        #expect(place(from: 230) == nil)
    }

    /// The first channel, whose messages this device has.
    private func withChannel(
        _ body: @MainActor (FfiSession, _ channel: String, _ all: [String]) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let all = try proof.messageIds(server: .primary, channel: 0)
            try await session.withDrawnConversation(channel, at: .newest) { window, screen in
                screen.scroll(to: .oldest)
                try await eventually { window.timeline.messageIds == all }
            }
            try await body(session, channel, all)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPlaceIsKeptOnceTheReaderRestsThere() async throws {
        try await withChannel { session, channel, all in
            let place = PlaceKeeper(
                session: session, channelId: channel, pause: .milliseconds(20))
            for message in all[10...12] {
                place.moved(to: FfiReadingPosition(messageId: message, offsetUnits: -7))
            }
            try await eventually {
                try session.readingPosition(channelId: channel)
                    == FfiReadingPosition(messageId: all[12], offsetUnits: -7)
            }
            place.moved(to: nil)
            try await eventually { try session.readingPosition(channelId: channel) == nil }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationOpensWhereItsReaderLeftIt() async throws {
        try await withChannel { session, channel, all in
            // Among the newest page, and too far from the end for the list to be there.
            let left = FfiReadingPosition(messageId: all[all.count - 15], offsetUnits: 0)
            try await withVisit(session, channel) { _, screen in
                try await eventually { screen.hasDrawn }
                screen.scroll(to: .at(.message(left.messageId)))
            }
            // It was the visit's end that kept it.
            try await eventually { try session.readingPosition(channelId: channel) == left }

            try await withVisit(session, channel, opensAtNewest: false) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .left(left) && screen.place == .at(.left(left)))
                #expect(!visit.isAtNewest && visit.lit == nil && visit.journey == nil)
                screen.scroll(to: .at(.newest))
                try await eventually { visit.isAtNewest }
            }
            try await eventually { try session.readingPosition(channelId: channel) == nil }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNewestMessageAndAFoundOneComeBeforeWhereTheReaderWas() async throws {
        try await withChannel { session, channel, all in
            func leave() async throws {
                try await session.saveReadingPosition(
                    channelId: channel,
                    position: FfiReadingPosition(messageId: all[20], offsetUnits: 0))
            }
            try await leave()
            try await withVisit(session, channel) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .newest)
            }
            try await eventually { try session.readingPosition(channelId: channel) == nil }

            try await leave()
            try await withVisit(
                session, channel, at: .ifHere(all[5]), opensAtNewest: false
            ) { visit, screen in
                try await eventually { screen.hasDrawn }
                #expect(visit.stage?.opening == .message(all[5]))
            }
        }
    }
}
