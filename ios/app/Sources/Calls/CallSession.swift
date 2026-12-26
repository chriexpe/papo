//! The microphone, the camera and the sound while a call runs: iOS's questions about the first two, and
//! what iOS does with the sound meanwhile. The rules of the sound, and who else of the app plays, are
//! `PlayingSound`'s.

import AVFoundation
import PapoModel
import PapoNative
import UIKit

final class CallSession: CallDevice {
    /// Hears what becomes of its sound.
    weak var call: RunningCall?

    private var news: [any NSObjectProtocol] = []
    /// A call runs or begins.
    private var isNeeded = false
    /// iOS has the sound for something else.
    private var isTaken = false
    /// Where the sound came out when it was last looked at.
    private var outputs: [String] = []

    func mayUseMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func mayUseCamera() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    func takeSound() async {
        isNeeded = true
        let hasSound = await PlayingSound.beginCall()
        // The person may have left meanwhile, and nobody would end this any more.
        guard isNeeded else { return }
        outputs = Self.currentOutputs()
        if news.isEmpty { listen() }
        if !hasSound { lose() }
    }

    func giveSoundBack() {
        news.forEach(NotificationCenter.default.removeObserver)
        news = []
        (isNeeded, isTaken) = (false, false)
        PlayingSound.endCall()
    }

    private func listen() {
        news = [
            hear(AVAudioSession.interruptionNotification) { session, kind in
                switch kind.flatMap(AVAudioSession.InterruptionType.init) {
                case .began: session.lose()
                case .ended: session.resume()
                default: break
                }
            },
            hear(AVAudioSession.routeChangeNotification) { session, _ in session.lookAtOutputs() },
            // It took everything with it that the engine had opened.
            hear(AVAudioSession.mediaServicesWereResetNotification) { session, _ in
                session.lose()
                session.outputs = []
                session.resume()
            },
            // iOS does not promise to say when an interruption is over.
            hear(UIApplication.didBecomeActiveNotification) { session, _ in
                if session.isTaken { session.resume() }
            },
        ]
    }

    /// `act` gets the kind of the interruption when there is one.
    private func hear(
        _ name: Notification.Name, act: @escaping @MainActor (CallSession, UInt?) -> Void
    ) -> any NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
            [weak self] news in
            let kind = news.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated { self.map { act($0, kind) } }
        }
    }

    private func lose() {
        guard !isTaken else { return }
        isTaken = true
        papo_ios_hold_speaker(true)
        call?.soundWasTaken()
    }

    private func resume() {
        Task {
            guard await SoundRules.resumeCall() else { return }
            guard isNeeded else { return PlayingSound.callIsGone() }
            guard isTaken else { return }
            isTaken = false
            papo_ios_hold_speaker(false)
            call?.soundCameBack()
            lookAtOutputs()
        }
    }

    private func lookAtOutputs() {
        let now = Self.currentOutputs()
        guard now != outputs, !isTaken else { return }
        outputs = now
        papo_ios_sound_moved()
        call?.soundMoved()
    }

    private static func currentOutputs() -> [String] {
        AVAudioSession.sharedInstance().currentRoute.outputs.map(\.uid)
    }
}
