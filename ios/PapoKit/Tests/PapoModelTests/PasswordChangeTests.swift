import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct PasswordChangeTests {
    private static let password = "Another-Secret-2"

    /// The form of an account that is signed in, filled in.
    private func withChange(
        body: @MainActor (FfiProductionProof, FfiSession, PasswordChange) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let change = PasswordChange(session: session, username: "boundary-proof")
            change.password = Self.password
            change.repeated = Self.password
            try await body(proof, session, change)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChangeSignsThisDeviceInAgainWithTheNewPassword() async throws {
        try await withChange { proof, session, change in
            let account = session.account()
            #expect(change.staysSignedIn && change.incomplete == nil)
            #expect(await change.save() == .signedIn)
            #expect(change.problem == nil && !change.isBusy)
            #expect(session.isClosed())
            let auth = try proof.client().accountAuth(account: account)
            try await eventually { auth.state() == .ready }
            // Its old sessions are over, and the new one is the only one.
            let counts = try await proof.initialSetupCounts(
                server: .primary, username: "boundary-proof")
            #expect(counts.activeSessions == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoeverDoesNotStaySignedInIsOutAtOnce() async throws {
        try await withChange { proof, session, change in
            change.staysSignedIn = false
            let auth = session.auth()
            #expect(await change.save() == .signedOut)
            try await eventually { auth.state() == .expired }
            // The account stays in the app, to be signed in to again.
            let id = session.account()
            let saved = try proof.client().observeAccounts(serverId: id.serverId).snapshot()
            #expect(saved.accounts.contains { $0.id == id })
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChangeCountsEvenWhenSigningInAgainDoesNotWork() async throws {
        try await withChange { proof, session, change in
            let auth = session.auth()
            try await proof.failNextAccountStep(server: .primary, step: .signIn, status: 500)
            #expect(await change.save() == .signedOut)
            #expect(change.problem == nil)
            try await eventually { auth.state() == .expired }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatRefusesLeavesEverythingAsItWas() async throws {
        try await withChange { proof, session, change in
            for (step, status, problem) in [
                (FfiProofAccountStep.preparePassword, 429, PasswordChange.Problem.tooManyAttempts),
                (.changePassword, 429, .tooManyAttempts), (.changePassword, 403, .failed),
            ] as [(FfiProofAccountStep, UInt16, PasswordChange.Problem)] {
                try await proof.failNextAccountStep(server: .primary, step: step, status: status)
                #expect(await change.save() == nil)
                #expect(change.problem == problem && !change.isBusy)
            }
            #expect(session.auth().state() == .ready)
            // Nothing about it has to be typed again.
            #expect(await change.save() == .signedIn)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAnswerThatNeverCameIsNotCalledAFailure() async throws {
        try await withChange { proof, _, change in
            try await proof.failNextAccountStep(
                server: .primary, step: .changePassword, status: 500)
            #expect(await change.save() == nil)
            #expect(change.problem == .unclear)
            change.password = ""
            #expect(change.problem == nil)
        }
    }

    @Test func whatWasNeverSentIsNotCalledUnclear() {
        typealias Problem = PasswordChange.Problem
        let unsent = FfiError.Request(reason: .notDispatched)
        #expect(Problem(FfiOperationError.Session(reason: unsent)) == .noAnswer)
        let lost = FfiError.Request(reason: .transport)
        #expect(Problem(FfiOperationError.Unknown(reason: lost)) == .unclear)
        let refusal = FfiError.Request(reason: .problem(status: 400, kind: .invalidParam))
        #expect(Problem(FfiOperationError.Session(reason: refusal)) == .refused)
    }

    @Test(.timeLimit(.minutes(1)))
    func bothEntriesHaveToHoldEnoughAndBeTheSame() async throws {
        try await withChange { proof, session, change in
            change.password = "short"
            #expect(change.incomplete == .password && !change.meetsRule)
            #expect(await change.save() == nil && change.problem == nil)
            change.password = Self.password
            change.repeated = ""
            #expect(change.incomplete == .repeated && change.meetsRule)
            change.repeated = Self.password + "3"
            #expect(await change.save() == nil && change.problem == .different)
            change.repeated = Self.password + String(repeating: "4", count: 100)
            #expect(change.repeated.unicodeScalars.count == 64 && change.problem == nil)
            #expect(session.auth().state() == .ready)
        }
    }
}
