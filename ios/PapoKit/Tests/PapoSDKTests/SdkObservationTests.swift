import PapoFFI
import Testing

@testable import PapoSDK

@MainActor
@Suite struct SdkObservationTests {
    /// Generated code ignores a cancelled task, so without `follow`'s own handling this would hang.
    @Test(.timeLimit(.minutes(1)))
    func cancellingTheTaskEndsAWaitForTheNextEvent() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel, opening: .live, config: .test) {
                timeline in
                let subscription = try timeline.subscribe()
                let following = Task { try await follow(subscription) { _ in } }
                try await Task.sleep(for: .milliseconds(50))
                following.cancel()
                try await following.value
                #expect(try await subscription.next() == nil)
            }
        }
    }

    @Test func aFailureInApplyEndsTheSubscription() async throws {
        struct Refused: Error {}
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel, opening: .live, config: .test) {
                timeline in
                let subscription = try timeline.subscribe()
                _ = try await proof.publishMessages(server: .primary, channel: 0, count: 1)
                await #expect(throws: Refused.self) {
                    try await follow(subscription) { _ in throw Refused() }
                }
                #expect(try await subscription.next() == nil)
            }
        }
    }

    @Test func whatArrivesAfterItsTaskWasCancelledIsReleasedUnseen() async throws {
        let gate = AsyncStream<Void>.makeStream()
        var released: [Int] = []
        let task = Task {
            try await withReleased(
                open: {
                    // As a generated call does: finishes although its task was cancelled.
                    await Task.detached { for await _ in gate.stream {} }.value
                    return 7
                },
                release: { released.append($0) },
                body: { _ in Issue.record("the cancelled screen was given the resource") }
            )
        }
        task.cancel()
        gate.continuation.finish()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(released == [7])
    }

    @Test func aFailureInTheBodyStillReleases() async throws {
        struct Refused: Error {}
        var released = 0
        await #expect(throws: Refused.self) {
            try await withReleased(
                open: { 1 }, release: { released += $0 }, body: { _ in throw Refused() })
        }
        #expect(released == 1)
    }
}
