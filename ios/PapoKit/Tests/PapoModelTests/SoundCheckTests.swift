//! The tests of the microphone and the speaker, with an engine and an iPhone that are made up.

import PapoFFI
import Synchronization
import Testing

@testable import PapoModel

/// Hands out what the test puts into it, until it is stopped.
private final class MadeUpMicrophone: FfiMicrophoneTest, @unchecked Sendable {
    let volumes = Mutex<[UInt16]>([])
    let isStopped = Mutex(false)
    private let readings = AsyncStream<FfiMicrophoneLevel>.makeStream()

    init() { super.init(noHandle: .init()) }
    required init(unsafeFromHandle handle: UInt64) { fatalError("made up") }

    func measure(_ dbov: Int8?) { readings.continuation.yield(.init(levelDbov: dbov)) }

    override func next() async throws -> FfiMicrophoneLevel? {
        for await reading in readings.stream { return reading }
        return nil
    }
    override func setInputVolume(percent: UInt16) { volumes.withLock { $0.append(percent) } }
    override func stop() {
        isStopped.withLock { $0 = true }
        readings.continuation.finish()
    }
}

private final class MadeUpSound: FfiTestSound, @unchecked Sendable {
    private let end = AsyncStream<Void>.makeStream()

    init() { super.init(noHandle: .init()) }
    required init(unsafeFromHandle handle: UInt64) { fatalError("made up") }

    func finish() { end.continuation.finish() }

    override func waitFinished() async throws { for await _ in end.stream {} }
    override func stop() { finish() }
}

private final class MadeUpTests: FfiDeviceTestsProtocol, @unchecked Sendable {
    let microphones = Mutex<[MadeUpMicrophone]>([])
    let sounds = Mutex<[MadeUpSound]>([])
    let playsSounds: Bool

    init(playsSounds: Bool = true) { self.playsSounds = playsSounds }

    var microphone: MadeUpMicrophone? { microphones.withLock { $0.last } }
    var sound: MadeUpSound? { sounds.withLock { $0.last } }

    func testMicrophone(
        inputVolumePercent: UInt16, noiseSuppression: Bool,
        noiseSuppressionLevel: FfiNoiseSuppressionLevel
    ) -> FfiMicrophoneTest {
        let microphone = MadeUpMicrophone()
        microphones.withLock { $0.append(microphone) }
        return microphone
    }

    func playTestSound(outputVolumePercent: UInt16) throws -> FfiTestSound {
        guard playsSounds else { throw FfiError.Unavailable }
        let sound = MadeUpSound()
        sounds.withLock { $0.append(sound) }
        return sound
    }

    func testCamera(destination: FfiVideoDestination) throws -> FfiCameraTest {
        throw FfiError.Unavailable
    }
}

@MainActor
@Suite struct SoundCheckTests {
    private let engine = MadeUpTests()
    private let device = CountingDevice()

    private func check() -> SoundCheck {
        SoundCheck(tests: engine, device: device)
    }

    @Test(.timeLimit(.minutes(1)))
    func theMicrophoneIsMeasuredUntilItIsStopped() async throws {
        let check = check()
        await check.listen()
        #expect(check.isListening && device.hasSound)
        let microphone = try #require(engine.microphone)
        microphone.measure(-20)
        try await eventually { check.level == -20 }
        microphone.measure(nil)
        try await eventually { check.level == nil }

        check.stopListening()
        #expect(!check.isListening && !device.hasSound)
        #expect(microphone.isStopped.withLock { $0 })
    }

    @Test func aRefusedMicrophoneIsSaidAndNothingOpens() async {
        device.letsUseMicrophone = false
        let check = check()
        await check.listen()
        #expect(!check.isListening && check.problem == .microphoneRefused)
        #expect(engine.microphone == nil && !device.hasSound)

        device.letsUseMicrophone = true
        await check.listen()
        #expect(check.isListening && check.problem == nil)
        check.stop()
    }

    @Test func aTestThatIsStoppedOnItsWayNeverBegins() async {
        let check = check()
        device.whileTakingSound = { check.stop() }
        await check.listen()
        #expect(!check.isListening && engine.microphone == nil && !device.hasSound)
        await check.play()
        #expect(!check.isPlaying && engine.sound == nil && !device.hasSound)
    }

    @Test func aRunningTestFollowsTheSettings() async throws {
        let check = check()
        await check.listen()
        let first = try #require(engine.microphone)
        var settings = FfiCallSettings.speaking
        settings.inputVolumePercent = 140
        check.adopt(settings)
        #expect(first.volumes.withLock { $0 } == [140])

        // The engine decides that when it opens the microphone.
        settings.noiseSuppression.toggle()
        check.adopt(settings)
        #expect(first.isStopped.withLock { $0 })
        #expect(engine.microphones.withLock { $0.count } == 2 && check.isListening)
        check.stop()
        check.reopenMicrophone()
        #expect(engine.microphones.withLock { $0.count } == 2, "nothing runs")
    }

    @Test(.timeLimit(.minutes(1)))
    func theSoundIsGivenBackAfterTheLastOfBothTests() async throws {
        let check = check()
        await check.listen()
        let playing = Task { await check.play() }
        try await eventually { engine.sound != nil }
        #expect(check.isPlaying)
        check.stopListening()
        #expect(device.hasSound)
        engine.sound?.finish()
        await playing.value
        #expect(!check.isPlaying && !device.hasSound && check.problem == nil)
    }

    @Test func aSoundThatCannotBePlayedIsSaid() async {
        let check = SoundCheck(tests: MadeUpTests(playsSounds: false), device: device)
        await check.play()
        #expect(!check.isPlaying && check.problem == .soundFailed && !device.hasSound)
    }

    @Test(.timeLimit(.minutes(1)))
    func leavingEndsBoth() async throws {
        let check = check()
        await check.listen()
        let playing = Task { await check.play() }
        try await eventually { engine.sound != nil }
        check.stop()
        await playing.value
        #expect(!check.isListening && !check.isPlaying && !device.hasSound)
        #expect(check.problem == nil)
    }
}
