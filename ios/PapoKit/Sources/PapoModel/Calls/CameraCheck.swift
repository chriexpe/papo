//! The settings' test of the camera. The engine opens it and says when it ends by itself; this asks iOS's
//! question before, and knows what became of the test.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class CameraCheck {
    public enum Problem: Equatable, Sendable {
        /// The person does not let the app use the camera.
        case refused
        case unavailable
        /// Another app has it.
        case busy
    }

    /// The camera is open, or about to be.
    public private(set) var isOn = false
    /// Of the last test, until the next one.
    public private(set) var problem: Problem?

    private let tests: any FfiDeviceTestsProtocol
    private let mayUseCamera: () async -> Bool
    @ObservationIgnored private var run: FfiCameraTest?
    /// Counts the tests, so that one that was stopped on its way does not begin after all.
    @ObservationIgnored private var test = 0

    public init(tests: any FfiDeviceTestsProtocol, mayUseCamera: @escaping () async -> Bool) {
        self.tests = tests
        self.mayUseCamera = mayUseCamera
    }

    isolated deinit { run?.stop() }

    /// Shows the camera in what `place` makes until `stop`, or until a call needs it. Returns when it is
    /// over.
    public func start(in place: () -> FfiVideoDestination?) async {
        guard !isOn else { return }
        (isOn, problem) = (true, nil)
        test += 1
        let test = test
        let isAllowed = await mayUseCamera()
        guard test == self.test else { return }
        guard isAllowed else { return end(.refused) }
        guard let destination = place(),
            let run = try? tests.testCamera(destination: destination)
        else { return end(.unavailable) }
        self.run = run
        let reason = await run.waitEnded()
        guard test == self.test else { return }
        switch reason {
        case .busy: end(.busy)
        case .unavailable: end(.unavailable)
        case .callTookIt, nil: end(nil)
        }
    }

    public func stop() {
        test += 1
        end(nil)
    }

    private func end(_ problem: Problem?) {
        run?.stop()
        (run, isOn) = (nil, false)
        if let problem { self.problem = problem }
    }
}
