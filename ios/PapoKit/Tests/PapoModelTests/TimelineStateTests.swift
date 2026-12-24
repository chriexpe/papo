import PapoFFI
import Testing

@testable import PapoModel

extension TimelineState {
    var messageIds: [String] {
        (image?.rows ?? []).compactMap { row in
            if case .message(let id) = row.id { id } else { nil }
        }
    }
}

@MainActor
@Suite struct TimelineStateTests {
    /// Opens the first channel at its newest message and follows it while `body` runs.
    private func withFollowedChannel(
        body: @MainActor (FfiProductionProof, FfiTimeline, TimelineState) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                try await body(proof, timeline, state)
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func olderPagesNewMessagesEditsAndDeletionsKeepTheServersOrder() async throws {
        try await withFollowedChannel { proof, timeline, state in
            var expected = try proof.messageIds(server: .primary, channel: 0)

            while state.messageIds.count < expected.count {
                let shown = state.messageIds.count
                _ = try await timeline.paginate(direction: .older)
                try await eventually { state.messageIds.count > shown }
            }
            #expect(state.messageIds == expected)

            expected += try await proof.publishMessages(server: .primary, channel: 0, count: 5)
            try await eventually { state.messageIds == expected }

            let removed = expected.remove(at: 10)
            #expect(try await proof.deleteMessage(server: .primary, id: removed))
            try await eventually { !state.messageIds.contains(removed) }
            #expect(state.messageIds == expected)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theStampIsTheOneThatCameWithTheRows() async throws {
        try await withFollowedChannel { proof, timeline, state in
            let old = try #require(state.image?.stamp)
            let new = try await proof.publishMessages(server: .primary, channel: 0, count: 1)
            try await eventually { state.messageIds.last == new[0] }

            // The rows' own stamp proves the new message was shown; the one before it cannot. The
            // SDK may publish again meanwhile, and then wants the stamp of those rows.
            var isAccepted = false
            while !isAccepted {
                let current = try #require(state.image)
                do {
                    try await timeline.reportVisible(
                        stamp: current.stamp, messageIds: new, continuity: .discontinuous)
                    isAccepted = true
                } catch FfiTimelineError.StaleSnapshot {
                    try await eventually { state.image?.revision != current.revision }
                }
            }
            await #expect(throws: FfiTimelineError.StaleSnapshot) {
                try await timeline.reportVisible(
                    stamp: old, messageIds: new, continuity: .discontinuous)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aReleasedWindowCannotBeFollowed() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                timeline.release()
                await #expect(throws: FfiTimelineError.Released) {
                    try await TimelineState().follow(timeline, of: session)
                }
            }
        }
    }
}
