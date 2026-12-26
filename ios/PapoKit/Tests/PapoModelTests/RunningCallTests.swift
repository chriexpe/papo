//! The running call against the loopback server, with media that the SDK's proof makes up.

import PapoFFI
import Testing

@testable import PapoModel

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
    func thePeopleOfOneCallDoNotShowInTheNext() async throws {
        try await withCall { call, device, place, proof in
            await call.join(place, with: .speaking)
            try await eventually { call.people.people.count == 1 }
            #expect(call.people(in: place, of: VoiceRooms()) === call.people)

            let next = CallPlace(
                account: place.account, channelId: proof.channelIds(server: .primary)[0])
            device.whileTakingSound = {
                #expect(call.standing == .starting(next))
                #expect(call.people(in: next, of: VoiceRooms()) == nil)
                #expect(call.talkers.isEmpty)
            }
            await call.join(next, with: .speaking)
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
    func theCameraShowsThePersonOnlyIfThePersonLetsTheAppUseIt() async throws {
        try await withCall { call, device, place, _ in
            device.letsUseCamera = false
            var settings = FfiCallSettings.speaking
            settings.cameraOn = true
            await call.join(place, with: settings)
            try await eventually { call.data != nil }
            #expect(call.missesCamera)
            #expect(call.data?.settings.cameraOn == false)

            call.missesCamera = false
            await call.setCamera(on: true)
            #expect(call.missesCamera)
            #expect(call.videos.tiles.isEmpty)

            device.letsUseCamera = true
            await call.setCamera(on: true)
            try await eventually { call.videos.tiles.count == 1 }
            // It is theirs, so nobody makes it the large one.
            #expect(call.videos.featured == nil)
            await call.setCamera(on: false)
            try await eventually { call.videos.tiles.isEmpty }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theCameraTurnsAroundAndBack() async throws {
        try await withCall { call, _, place, _ in
            await call.join(place, with: .speaking)
            try await eventually { call.data != nil }
            call.turnCameraAround()
            try await eventually { call.data?.settings.cameraFacing == .back }
            call.turnCameraAround()
            try await eventually { call.data?.settings.cameraFacing == .front }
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
