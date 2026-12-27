//! Sharing the own screen in a call against the loopback server, with a screen that nobody captures.

import PapoFFI
import Testing

@testable import PapoModel

/// An iPhone whose person answers as a test says.
@MainActor
private final class MadeUpCapture: ScreenCapture {
    struct Broken: Error {}

    var answer: () throws -> FfiScreenSource? = { proofScreen() }
    private(set) var end: (Bool) -> Void = { _ in }

    func begin(ended: @escaping @MainActor (Bool) -> Void) async throws -> FfiScreenSource? {
        end = ended
        return try answer()
    }
}

@MainActor
@Suite struct ScreenSharingTests {
    private func withSharing(
        _ body: @MainActor (ScreenSharing, MadeUpCapture, RunningCall) async throws -> Void
    ) async throws {
        try await withCall { call, _, place, proof in
            await call.join(place, with: .speaking)
            try await eventually { call.data != nil }
            let capture = MadeUpCapture()
            try await body(
                ScreenSharing(client: try proof.client(), capture: capture), capture, call)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theScreenIsSharedUntilThePersonStopsIt() async throws {
        try await withSharing { sharing, _, call in
            await sharing.start()
            try await eventually { call.data?.screenShare != nil }
            try await eventually { call.people.people.first?.sharesScreen == true }
            sharing.stop()
            try await eventually { call.data?.screenShare == nil }
            #expect(!sharing.hasFailed)
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func aCaptureThatEndsByItselfEndsTheShareAndOnlyAFaultIsTold(byPerson: Bool) async throws {
        try await withSharing { sharing, capture, call in
            await sharing.start()
            try await eventually { call.data?.screenShare != nil }
            capture.end(byPerson)
            try await eventually { call.data?.screenShare == nil }
            #expect(sharing.hasFailed != byPerson)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nothingIsSharedWhenThePersonSaysNoOrItCannotBegin() async throws {
        try await withSharing { sharing, capture, call in
            capture.answer = { nil }
            await sharing.start()
            #expect(!sharing.hasFailed)
            capture.answer = { throw MadeUpCapture.Broken() }
            await sharing.start()
            #expect(sharing.hasFailed)
            #expect(call.data?.screenShare == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAnswerThatComesAfterTheCallLetsGoOfTheScreen() async throws {
        try await withSharing { sharing, capture, call in
            let screen = proofScreen()
            let place = try #require(call.data?.place)
            capture.answer = {
                call.leave()
                return screen
            }
            await sharing.start()
            #expect(!sharing.hasFailed)
            await call.join(place, with: .speaking)
            try await eventually { call.data != nil }
            // Nothing is left in it to share.
            let running = try #require(call.client.activeCall())
            #expect(throws: FfiCallError.self) { try running.startScreenShare(source: screen) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theEndOfAnOlderCaptureLeavesTheNewerShare() async throws {
        try await withSharing { sharing, capture, call in
            await sharing.start()
            let endOlder = capture.end
            await sharing.start()
            try await eventually { call.data?.screenShare != nil }
            endOlder(false)
            #expect(!sharing.hasFailed)
            // Whatever was asked of the call before this is done once this shows.
            await call.setMicrophone(on: false)
            try await eventually { call.data?.settings.audio == .micOff }
            #expect(call.data?.screenShare != nil)
        }
    }
}
