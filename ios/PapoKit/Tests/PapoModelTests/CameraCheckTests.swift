//! The test of the camera, with an engine that is made up.

import PapoFFI
import Synchronization
import Testing

@testable import PapoModel

private final class MadeUpPlace: FfiVideoDestination, @unchecked Sendable {
    init() { super.init(noHandle: .init()) }
    required init(unsafeFromHandle handle: UInt64) { fatalError("made up") }
}

private final class MadeUpCamera: FfiCameraTest, @unchecked Sendable {
    let isStopped = Mutex(false)
    private let end = AsyncStream<FfiCameraTestEnd>.makeStream()

    init() { super.init(noHandle: .init()) }
    required init(unsafeFromHandle handle: UInt64) { fatalError("made up") }

    func finish(_ reason: FfiCameraTestEnd) { end.continuation.yield(reason) }

    override func waitEnded() async -> FfiCameraTestEnd? {
        for await reason in end.stream { return reason }
        return nil
    }
    override func stop() {
        isStopped.withLock { $0 = true }
        end.continuation.finish()
    }
}

private final class MadeUpTests: FfiDeviceTestsProtocol, @unchecked Sendable {
    let cameras = Mutex<[MadeUpCamera]>([])

    func testCamera(destination: FfiVideoDestination) throws -> FfiCameraTest {
        let camera = MadeUpCamera()
        cameras.withLock { $0.append(camera) }
        return camera
    }

    func testMicrophone(
        inputVolumePercent: UInt16, noiseSuppression: Bool,
        noiseSuppressionLevel: FfiNoiseSuppressionLevel
    ) -> FfiMicrophoneTest { fatalError("not of the camera") }

    func playTestSound(outputVolumePercent: UInt16) throws -> FfiTestSound {
        throw FfiError.Unavailable
    }
}

@MainActor
@Suite struct CameraCheckTests {
    private let engine = MadeUpTests()

    private var camera: MadeUpCamera? { engine.cameras.withLock { $0.last } }

    private func check(mayUseCamera: Bool = true) -> CameraCheck {
        CameraCheck(tests: engine) { mayUseCamera }
    }

    @Test(.timeLimit(.minutes(1)))
    func theCameraIsOpenUntilItIsStopped() async throws {
        let check = check()
        let test = Task { await check.start { MadeUpPlace() } }
        try await eventually { camera != nil }
        #expect(check.isOn)
        check.stop()
        await test.value
        #expect(!check.isOn && check.problem == nil)
        #expect(camera?.isStopped.withLock { $0 } == true)
    }

    @Test(.timeLimit(.minutes(1)))
    func aTestThatEndsByItselfSaysWhyUnlessACallTookTheCamera() async throws {
        let ends: [(FfiCameraTestEnd, CameraCheck.Problem?)] = [
            (.busy, .busy), (.unavailable, .unavailable), (.callTookIt, nil),
        ]
        for (reason, problem) in ends {
            let check = check()
            let before = engine.cameras.withLock { $0.count }
            let test = Task { await check.start { MadeUpPlace() } }
            try await eventually { engine.cameras.withLock { $0.count } > before }
            camera?.finish(reason)
            await test.value
            #expect(!check.isOn && check.problem == problem)
        }
    }

    @Test func withoutThePermissionNothingOpens() async {
        let check = check(mayUseCamera: false)
        await check.start { MadeUpPlace() }
        #expect(check.problem == .refused && !check.isOn && camera == nil)
    }

    @Test func withoutAPlaceForThePictureNothingOpens() async {
        let check = check()
        await check.start { nil }
        #expect(check.problem == .unavailable && camera == nil)
    }
}
