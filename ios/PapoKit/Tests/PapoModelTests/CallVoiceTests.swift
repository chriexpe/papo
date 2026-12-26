//! The running call goes by the settings, and says when there is something to hold to talk.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct CallVoiceTests {
    @Test(.timeLimit(.minutes(1)))
    func aRunningCallFollowsEveryChange() async throws {
        try await withSettings { settings in
            try await withCall { call, _, place, _ in
                let following = Task { await call.follow(settings) }
                defer { following.cancel() }
                await call.join(place, with: settings.voice.call)
                try await eventually { call.data != nil }

                settings.voice.call.inputVolumePercent = 70
                settings.voice.call.outputVolumePercent = 130
                settings.voice.call.echoCancellation = false
                settings.voice.call.noiseSuppression = false
                settings.voice.call.noiseSuppressionLevel = .high
                settings.voice.call.input.mode = .pushToTalk
                settings.voice.call.input.releaseDelayMs = 500
                try await eventually { call.data?.settings == settings.voice.call }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aCallAdoptsWhatChangedWhileItBegan() async throws {
        try await withSettings { settings in
            try await withCall { call, device, place, _ in
                let following = Task { await call.follow(settings) }
                defer { following.cancel() }
                device.whileTakingSound = { settings.voice.call.input.automaticSensitivity = false }
                await call.join(place, with: settings.voice.call)
                try await eventually {
                    call.data?.settings.input.automaticSensitivity == false
                }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func joiningWithoutTheMicrophoneLeavesTheOneThatIsOn() async throws {
        try await withSettings { settings in
            try await withCall { call, _, place, _ in
                let following = Task { await call.follow(settings) }
                defer { following.cancel() }
                await call.join(place, with: settings.voice.call)
                try await eventually { call.data != nil }

                settings.voice.joinsWithoutMicrophone = true
                settings.voice.call.outputVolumePercent = 90
                try await eventually { call.data?.settings.outputVolumePercent == 90 }
                #expect(call.data?.settings.audio == .live)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func thereIsAButtonToHoldOnlyWhenItWouldDoSomething() async throws {
        try await withCall { call, _, place, _ in
            #expect(call.talking == nil)
            var settings = FfiCallSettings.speaking
            settings.input.mode = .pushToTalk
            await call.join(place, with: settings)
            try await eventually { call.talking == .waiting }

            await call.setMicrophone(on: false)
            try await eventually { call.talking == nil }
            await call.setMicrophone(on: true)
            try await eventually { call.talking == .waiting }

            // The proof's engine never opens a microphone, so nothing is ever sent.
            var data = try #require(call.data)
            data.microphoneTransmission = .sending
            #expect(data.talking == .sending)
            data.settings.input.mode = .voiceActivity
            #expect(data.talking == nil)

            call.leave()
            #expect(call.talking == nil)
        }
    }

    private func withSettings(
        _ body: (DeviceSettings) async throws -> Void
    ) async throws {
        let name = "CallVoiceTests." + UUID().uuidString
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        try await body(DeviceSettings(store: store))
    }
}
