import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct ChannelMutesTests {
    /// Any moment will do where the mute has no end or is refused.
    private let someMoment = Date(timeIntervalSince1970: 1_767_225_600)

    /// Opens the account of a server whose third channel got a message that nobody saw.
    private func withUnreadChannel(
        body: @MainActor (OpenAccount, FfiProductionProof, _ channel: String) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            let channel = proof.channelIds(server: .primary)[2]
            _ = try await proof.publishMessages(server: .primary, channel: 2, count: 1)
            try await eventually { account.isUnread(channel) }
            try await body(account, proof, channel)
            following.cancel()
            await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChannelIsMutedUntilItIsUnmuted() async throws {
        try await withUnreadChannel { account, proof, channel in
            #expect(account.mutes[channel] == nil)
            try await account.mute(channelId: channel, for: .always, from: someMoment)
            try await eventually { account.mutes[channel] == .always }
            #expect(account.mutes[proof.channelIds(server: .primary)[0]] == nil)

            try await account.unmute(channelId: channel)
            try await eventually { account.mutes[channel] == nil }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMutedChannelCanStillBeMarkedAsRead() async throws {
        try await withUnreadChannel { account, _, channel in
            try await account.mute(channelId: channel, for: .always, from: someMoment)
            try await eventually { account.mutes[channel] != nil }
            #expect(account.isUnread(channel))
            try await account.markRead(channelId: channel)
            try await eventually { !account.isUnread(channel) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMuteEndsByItselfWhenItsTimeIsOver() async throws {
        try await withUnreadChannel { account, proof, channel in
            let now = Date(unixMicroseconds: try proof.freezeNotificationClock())
            try await account.mute(channelId: channel, for: .quarterHour, from: now)
            try await eventually {
                account.mutes[channel] == .until(now.addingTimeInterval(15 * 60))
            }
            for _ in 1...14 { try proof.advanceNotificationClock(micros: 60_000_000) }
            try await account.unmute(channelId: proof.channelIds(server: .primary)[0])
            #expect(account.mutes[channel] != nil)

            try proof.advanceNotificationClock(micros: 60_000_000)
            try await eventually { account.mutes[channel] == nil }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anotherLengthTakesThePlaceOfTheFirst() async throws {
        try await withUnreadChannel { account, proof, channel in
            let now = Date(unixMicroseconds: try proof.freezeNotificationClock())
            try await account.mute(channelId: channel, for: .always, from: now)
            for (length, hours) in [(MuteLength.hour, 1.0), (.eightHours, 8), (.day, 24)] {
                try await account.mute(channelId: channel, for: length, from: now)
                try await eventually {
                    account.mutes[channel] == .until(now.addingTimeInterval(hours * 3600))
                }
            }
        }
    }

    /// Nothing holds the account afterwards, which would keep its files open.
    private func muteAndShutDown(
        _ proof: FfiProductionProof, _ channel: String
    ) async throws -> FfiAccountId {
        let account = OpenAccount(try await proof.login(server: .primary))
        try await account.mute(channelId: channel, for: .always, from: someMoment)
        try await proof.client().shutDown()
        return account.id
    }

    @Test(.timeLimit(.minutes(1)))
    func aMuteIsStillThereWhenTheAppStartsAgain() async throws {
        try await withProof { proof in
            let channel = proof.channelIds(server: .primary)[2]
            let account = try await muteAndShutDown(proof, channel)
            let client = try await proof.reopened()
            try await eventually { (try? client.session(account: account)) != nil }
            let session = try client.session(account: account)
            let mutes = ChannelMutes()
            let following = Task { try await mutes.follow(session) }
            try await eventually { mutes[channel] == .always }
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAccountThatIsGoneMutesNothing() async throws {
        try await withUnreadChannel { account, proof, channel in
            try await proof.client().shutDown()
            await #expect(throws: (any Error).self) {
                try await account.mute(channelId: channel, for: .hour, from: someMoment)
            }
        }
    }
}

extension OpenAccount {
    fileprivate func isUnread(_ channelId: String) -> Bool {
        channels.channels.contains { $0.id == channelId && $0.badge.hasUnread }
    }
}
