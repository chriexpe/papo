import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct ActiveSessionsTests {
    /// An account that is signed in twice, and which of the two is `session`.
    private func withTwoSessions(
        body:
            @MainActor (FfiProductionProof, FfiSession, ActiveSessions, _ own: String) async throws
            -> Void
    ) async throws {
        try await withProofServer { proof, first in
            let before = ActiveSessions(session: first)
            await before.read()
            let old = try #require(before.sessions?.first)
            #expect(before.sessions?.count == 1 && before.problem == nil)
            // The first one goes on on the server, as on another device.
            let session = try await proof.replaceAccount(server: .primary)
            try await session.online()
            let sessions = ActiveSessions(session: session)
            #expect(sessions.sessions == nil)
            await sessions.read()
            let own = try #require(sessions.sessions?.first { $0.id != old.id })
            #expect(sessions.sessions?.count == 2)
            try await body(proof, session, sessions, own.id)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func everySessionIsListedWithWhatTheServerSaysOfIt() async throws {
        try await withTwoSessions { _, _, sessions, _ in
            for session in try #require(sessions.sessions) {
                #expect(session.start == Date(timeIntervalSince1970: 1_767_225_600))
                #expect(session.id.hasSuffix(session.mark) && session.mark.count == 8)
                #expect(session.end != nil)
            }
            #expect(!sessions.isReading)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anotherSessionEndsAndThisOneGoesOn() async throws {
        try await withTwoSessions { _, session, sessions, own in
            let other = try #require(sessions.sessions?.first { $0.id != own })
            await sessions.end(other.id)
            #expect(sessions.sessions?.map(\.id) == [own])
            #expect(sessions.problem == nil && !sessions.isEnding(other.id))
            #expect(session.auth().state() == .ready)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func endingThisSessionShowsAtOnceThatTheAccountIsOut() async throws {
        try await withTwoSessions { _, session, sessions, own in
            await sessions.end(own)
            #expect(sessions.problem == .notRead)
            try await eventually { session.auth().state() == .expired }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSessionThatIsOverAlreadyLeavesTheList() async throws {
        try await withTwoSessions { _, session, sessions, own in
            let other = try #require(sessions.sessions?.first { $0.id != own })
            _ = try await session.auth().dropConnection(connectionId: other.id)
            await sessions.end(other.id)
            #expect(sessions.sessions?.map(\.id) == [own] && sessions.problem == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSessionThatDoesNotEndStaysAndCanBeEndedAgain() async throws {
        try await withTwoSessions { proof, _, sessions, own in
            let other = try #require(sessions.sessions?.first { $0.id != own })
            try await proof.failNextAccountStep(server: .primary, step: .endSession, status: 500)
            await sessions.end(other.id)
            #expect(sessions.problem == .notEnded(other.id) && sessions.sessions?.count == 2)
            await sessions.end(other.id)
            #expect(sessions.sessions?.map(\.id) == [own] && sessions.problem == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aListThatIsAskedForDuringAnotherReadingIsReadOnceMore() async throws {
        try await withTwoSessions { proof, _, sessions, _ in
            let answer = try await proof.holdAccountStep(server: .primary, step: .readSessions)
            let first = Task { await sessions.read() }
            try await answer.started()
            // Its page may have closed, which ends the reading for nobody else.
            first.cancel()
            var hasAsked = false
            let second = Task {
                hasAsked = true
                await sessions.read()
            }
            try await eventually { hasAsked }
            // Shows whose answer counts.
            try await proof.failNextAccountStep(server: .primary, step: .readSessions, status: 500)
            answer.release()
            await second.value
            #expect(sessions.problem == .notRead && !sessions.isReading)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aListThatCannotBeReadKeepsWhatWasThere() async throws {
        try await withProofServer { proof, session in
            let sessions = ActiveSessions(session: session)
            try await proof.failNextAccountStep(server: .primary, step: .readSessions, status: 500)
            await sessions.read()
            #expect(sessions.problem == .notRead && sessions.sessions == nil)
            await sessions.read()
            #expect(sessions.problem == nil && sessions.sessions?.count == 1)
            try await proof.failNextAccountStep(server: .primary, step: .readSessions, status: 500)
            await sessions.read()
            #expect(sessions.problem == .notRead && sessions.sessions?.count == 1)
        }
    }
}
