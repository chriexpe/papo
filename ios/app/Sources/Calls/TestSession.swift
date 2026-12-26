//! The iPhone's side of the settings' sound tests: the same sound as a call has, and what iOS does with
//! it meanwhile. A test does not wait for an interruption to end, as a call does.

import AVFoundation
import PapoFFI
import PapoModel

final class TestSession: SoundDevice {
    /// Hears what becomes of its sound.
    fileprivate weak var check: SoundCheck?

    private var news: [any NSObjectProtocol] = []
    /// Where the sound came from and went when it was last looked at.
    private var route: [String] = []

    func mayUseMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func takeSound() async {
        // Before the wait: the test may be stopped meanwhile, which ends this as well.
        if news.isEmpty { listen() }
        await PlayingSound.beginCall(for: .test)
        route = Self.currentRoute()
    }

    func giveSoundBack() {
        news.forEach(NotificationCenter.default.removeObserver)
        news = []
        PlayingSound.endCall(for: .test)
    }

    private func listen() {
        news = [
            hear(AVAudioSession.interruptionNotification) { $0.check?.stop() },
            hear(AVAudioSession.mediaServicesWereResetNotification) { $0.check?.stop() },
            hear(AVAudioSession.routeChangeNotification) { $0.lookAtRoute() },
        ]
    }

    private func hear(
        _ name: Notification.Name, act: @escaping @MainActor (TestSession) -> Void
    ) -> any NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self.map(act) }
        }
    }

    private func lookAtRoute() {
        let now = Self.currentRoute()
        guard now != route else { return }
        route = now
        check?.reopenMicrophone()
    }

    private static func currentRoute() -> [String] {
        let route = AVAudioSession.sharedInstance().currentRoute
        return (route.inputs + route.outputs).map(\.uid)
    }
}

extension SoundCheck {
    static func onThisIPhone(_ tests: FfiDeviceTests) -> SoundCheck {
        let session = TestSession()
        let check = SoundCheck(tests: tests, device: session)
        session.check = check
        return check
    }
}
