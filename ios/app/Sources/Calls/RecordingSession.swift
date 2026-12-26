//! The microphone and the sound while a voice message is recorded: iOS's question about the one, and
//! what iOS does with the other meanwhile. Who else of the app plays is `PlayingSound`'s.

import AVFoundation
import PapoModel
import UIKit

final class RecordingSession: RecordingDevice {
    /// Hears what becomes of its sound.
    weak var recorder: VoiceRecorder?

    private var news: [any NSObjectProtocol] = []

    var microphoneAccess: MicrophoneAccess {
        switch AVAudioApplication.shared.recordPermission {
        case .undetermined: .unasked
        case .granted: .allowed
        case .denied: .refused
        @unknown default: .refused
        }
    }

    func askForMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func takeSound() async -> Bool {
        listen()
        // Nobody touches the screen meanwhile. Locked, the iPhone would end the recording.
        UIApplication.shared.isIdleTimerDisabled = true
        return await PlayingSound.beginRecording(self)
    }

    func giveSoundBack() {
        news.forEach(NotificationCenter.default.removeObserver)
        news = []
        UIApplication.shared.isIdleTimerDisabled = false
        PlayingSound.endRecording(self)
    }

    func makeWayForCall() async { await recorder?.makeWayForCall() }

    private func listen() {
        news = [
            // A phone call or Siri.
            NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
            ) { [weak self] news in
                let kind = news.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard kind == AVAudioSession.InterruptionType.began.rawValue else { return }
                MainActor.assumeIsolated { self?.pause() }
            },
            // It took the open microphone with it.
            NotificationCenter.default.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification, object: nil,
                queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.pause() } },
        ]
    }
}

extension RecordingSession: SoundSource {
    var soundMode: AVAudioSession.Mode { .default }

    /// A recording that stands still is over, and kept.
    func pause() { recorder?.stop() }
}

extension SoundRules {
    /// False when iOS gives the sound to something else, such as a phone call.
    ///
    /// With headphones connected over Bluetooth the iPhone's own microphone records, which hears more
    /// than theirs. What the app plays by these rules comes from the loudspeaker.
    @concurrent
    nonisolated static func startRecording() async -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: .defaultToSpeaker)
            try session.setActive(true)
            return true
        } catch {
            return false
        }
    }
}
