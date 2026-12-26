//! The running call against the loopback server, with media that the SDK's proof makes up.

import PapoFFI
import Testing

@testable import PapoModel

/// An iPhone that keeps count of what a call asks of it.
@MainActor
private final class CountingDevice: CallDevice {
    var letsUseMicrophone = true
    private(set) var hasSound = false
    private(set) var asked = 0
    var whileTakingSound: () -> Void = {}

    func mayUseMicrophone() async -> Bool {
        asked += 1
        return letsUseMicrophone
    }

    func takeSound() async {
        hasSound = true
        whileTakingSound()
    }

    func giveSoundBack() { hasSound = false }
}

@MainActor
@Suite struct RunningCallTests {
    @Test(.timeLimit(.minutes(1)))
    func aCallRunsUntilThePersonLeavesItAndOffersTheWayBack() async throws {
        try await withCall { call, device, place, _ in
            await call.join(place, with: .speaking)
            try await eventually { call.data?.place == place }
            #expect(device.hasSound)
            #expect(call.after(place) == nil)
            try await eventually { call.people.people.count == 1 }
            #expect(call.people.people.first?.isYou == true)
            // The proof's engine never reaches anybody.
            #expect(call.trouble == .connecting)

            call.leave()
            #expect(call.people.people.isEmpty)
            #expect(call.trouble == nil)
            try await eventually { call.after(place)?.retry == .rejoin }
            #expect(call.after(place)?.setback == nil)
            #expect(!device.hasSound)

            call.forgetPast()
            #expect(call.standing == .none)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aCallIsJoinedAgainInTheSamePlace() async throws {
        try await withCall { call, device, place, _ in
            await call.join(place, with: .speaking)
            try await eventually { call.data != nil }
            let first = call.data?.attempt
            call.leave()
            await call.join(place, with: .speaking)
            try await eventually { call.data.map { $0.attempt != first } ?? false }
            #expect(call.after(place) == nil)
            #expect(device.hasSound)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedCallSaysWhyAndGivesTheSoundBack() async throws {
        try await withCall { call, device, place, proof in
            let text = CallPlace(
                account: place.account, channelId: proof.channelIds(server: .primary)[0])
            await call.join(text, with: .speaking)
            #expect(call.after(text)?.setback == .failed)
            #expect(!device.hasSound)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedCallLeavesTheOneThatRuns() async throws {
        try await withCall { call, device, place, proof in
            await call.join(place, with: .speaking)
            try await eventually { call.data != nil }
            let text = CallPlace(
                account: place.account, channelId: proof.channelIds(server: .primary)[0])
            await call.join(text, with: .speaking)
            #expect(call.after(text)?.setback == .failed)
            #expect(call.data?.place == place)
            #expect(device.hasSound)
            // It is still heard of.
            await call.setMicrophone(on: false)
            try await eventually { call.data?.settings.audio == .micOff }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aCallThatIsLeftOnTheWayNeverRuns() async throws {
        try await withCall { call, device, place, proof in
            device.whileTakingSound = {
                #expect(call.standing == .starting(place))
                call.leave()
            }
            await call.join(place, with: .speaking)
            #expect(call.standing == .none)
            #expect(!device.hasSound)
            let client = try proof.client()
            #expect(client.activeCall() == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutTheMicrophoneThePersonOnlyListens() async throws {
        try await withCall { call, device, place, _ in
            device.letsUseMicrophone = false
            await call.join(place, with: .speaking)
            try await eventually { call.data?.settings.audio == .micOff }
            #expect(call.missesMicrophone)

            call.missesMicrophone = false
            await call.setMicrophone(on: true)
            #expect(call.missesMicrophone)
            #expect(call.data?.settings.audio == .micOff)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nobodyIsAskedForAMicrophoneThatStaysOff() async throws {
        try await withCall { call, device, place, _ in
            var silent = FfiCallSettings.speaking
            silent.audio = .micOff
            await call.join(place, with: silent)
            try await eventually { call.data != nil }
            #expect(device.asked == 0)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theMicrophoneStaysOffAfterIosTookTheSound() async throws {
        try await withCall { call, _, place, _ in
            await call.join(place, with: .speaking)
            try await eventually { call.data?.settings.audio == .live }
            call.soundWasTaken()
            try await eventually { call.data?.settings.audio == .micOff }
            call.soundCameBack()
            try await eventually { call.data?.hostAudioFocus == true }
            #expect(call.data?.settings.audio == .micOff)
            await call.setMicrophone(on: true)
            try await eventually { call.data?.settings.audio == .live }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func soundThatComesBackBringsTheMicrophoneWithIt() async throws {
        try await withCall { call, _, place, _ in
            await call.join(place, with: .speaking)
            try await eventually { call.data?.settings.audio == .live }
            call.setSound(on: false)
            try await eventually {
                call.data?.settings.audio == .soundOff(micWasOff: false)
            }
            call.setSound(on: true)
            try await eventually { call.data?.settings.audio == .live }
        }
    }
}

extension FfiCallSettings {
    fileprivate static var speaking: FfiCallSettings {
        var settings = defaultCallSettings()
        settings.audio = .live
        return settings
    }
}

extension RunningCall {
    fileprivate var data: FfiActiveCallData? {
        if case .running(let data) = standing { data } else { nil }
    }
}

@MainActor
private func withCall(
    _ body:
        @MainActor (RunningCall, CountingDevice, CallPlace, FfiProductionProof) async throws -> Void
) async throws {
    try await withProofServer { proof, session in
        let device = CountingDevice()
        let call = RunningCall(client: try proof.client(), device: device)
        let following = Task { try await call.follow() }
        let place = CallPlace(
            account: session.account(), channelId: proof.voiceChannel(server: .primary))
        try await eventually {
            try session.connectVoice(channelId: place.channelId) == .allowed
        }
        try await body(call, device, place, proof)
        call.leave()
        following.cancel()
        try await following.value
    }
}
