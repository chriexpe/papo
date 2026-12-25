//! Changing "Mention when replying" on the server: what shows meanwhile, and after it was refused.

import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ReplyDefaultTests {
    private func withSetting(
        _ body: @MainActor (FfiProductionProof, FfiSession, ReplyDefault) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let setting = ReplyDefault()
            #expect(!setting.isKnown)
            let following = Task { try await setting.follow(session) }
            try await eventually { setting.isKnown }
            try await body(proof, session, setting)
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChangeCountsOnceTheServerHasIt() async throws {
        try await withSetting { proof, session, setting in
            let hold = try await proof.holdSettingsChange(server: .primary)
            let changing = Task { await setting.change(to: false, by: session) }
            try await hold.waitStarted()
            #expect(setting.changingTo == false && setting.notifiesAuthor)
            // A second tap does not queue up behind the first.
            await setting.change(to: false, by: session)
            hold.release()
            await changing.value
            #expect(setting.changingTo == nil && !setting.notifiesAuthor && !setting.hasFailed)

            let elsewhere = ReplyDefault()
            let following = Task { try await elsewhere.follow(session) }
            try await eventually { elsewhere.isKnown }
            #expect(!elsewhere.notifiesAuthor)
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedChangeLeavesTheOldValueUntilTheNextOne() async throws {
        try await withSetting { proof, session, setting in
            try await proof.refuseNextSettingsChange(server: .primary)
            await setting.change(to: false, by: session)
            #expect(setting.notifiesAuthor && setting.hasFailed && setting.changingTo == nil)

            await setting.change(to: false, by: session)
            #expect(!setting.notifiesAuthor && !setting.hasFailed)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatTheServerSaysLaterEndsAFailure() async throws {
        try await withSetting { proof, session, setting in
            try await proof.refuseNextSettingsChange(server: .primary)
            await setting.change(to: false, by: session)
            #expect(setting.hasFailed)
            // As from another device.
            _ = try await session.operations().changeNotificationSwitch(
                change: .notifyReply(value: false))
            try await eventually { !setting.hasFailed }
            #expect(!setting.notifiesAuthor)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nothingIsAskedBeforeTheSettingIsKnownOrAfterTheAccountLeft() async throws {
        try await withSetting { _, session, setting in
            let unknown = ReplyDefault()
            await unknown.change(to: false, by: session)
            #expect(!unknown.hasFailed && unknown.notifiesAuthor)

            try await session.auth().logout()
            await setting.change(to: false, by: session)
            #expect(setting.hasFailed && setting.notifiesAuthor)
        }
    }
}
