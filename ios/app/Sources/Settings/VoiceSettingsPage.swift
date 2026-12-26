//! The settings of calls on this iPhone: the camera, the microphone and what it sends, the speaker, and how a call
//! is joined. The microphone opens only for a test that the person began, which ends with the page.

import AVFoundation
import PapoFFI
import PapoModel
import SwiftUI

struct VoiceSettingsPage: View {
    let model: AppModel

    @Environment(\.scenePhase) private var phase
    /// Nil when the engine has no tests.
    @State private var check: SoundCheck?
    @State private var cameraCheck: CameraCheck?

    init(model: AppModel) {
        self.model = model
        let tests = model.client.deviceTests()
        _check = State(initialValue: tests.map(SoundCheck.onThisIPhone))
        _cameraCheck = State(
            initialValue: tests.map {
                CameraCheck(tests: $0) { await AVCaptureDevice.requestAccess(for: .video) }
            })
    }

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage(name: SettingsPlace.voice.name) {
            Section("Camera") { CameraRows(check: cameraCheck) }
            Section("Microphone") {
                volume(.inputVolume, $settings.voice.call.inputVolumePercent)
                if let check { MicrophoneTestRows(check: check, mark: settings.voice.threshold) }
                InputRows(voice: $settings.voice, support: model.audioSupport)
                if model.audioSupport.processing { processing($settings.voice.call) }
            }
            Section("Speaker") {
                volume(.outputVolume, $settings.voice.call.outputVolumePercent)
                if let check { SpeakerTestRow(check: check) }
            }
            Section("Calls") {
                Toggle(isOn: $settings.voice.joinsWithoutMicrophone) {
                    SettingsLabel(.joinsWithoutMicrophone)
                }
                .settingsRow(.joinsWithoutMicrophone)
            }
        }
        .onChange(of: settings.voice.call, initial: true) { _, call in check?.adopt(call) }
        // Not when iOS only covers the app, as with its question about the microphone.
        .onChange(of: phase) {
            guard phase == .background else { return }
            check?.stop()
            cameraCheck?.stop()
        }
        .onDisappear { check?.stop() }
    }

    private func volume(_ setting: Setting, _ percent: Binding<UInt16>) -> some View {
        SettingsSlider(setting: setting, value: percent, range: VoiceSettings.volumes, step: 5) {
            (Double($0) / 100).formatted(.percent.precision(.fractionLength(0)))
        }
    }

    @ViewBuilder private func processing(_ call: Binding<FfiCallSettings>) -> some View {
        Toggle(isOn: call.noiseSuppression) { SettingsLabel(.noiseSuppression) }
            .settingsRow(.noiseSuppression)
        if call.wrappedValue.noiseSuppression {
            SettingsChoice(
                setting: .noiseLevel, value: call.noiseSuppressionLevel,
                choices: FfiNoiseSuppressionLevel.all
            ) { $0.name }
        }
        Toggle(isOn: call.echoCancellation) { SettingsLabel(.echoCancellation) }
            .settingsRow(.echoCancellation)
    }
}

/// When the open microphone is sent, with the rows of the chosen way alone.
private struct InputRows: View {
    @Binding var voice: VoiceSettings
    let support: FfiAudioSupport

    var body: some View {
        SettingsChoice(
            setting: .inputMode, value: $voice.call.input.mode, choices: FfiInputMode.all
        ) { $0.name }
        if voice.call.input.mode == .pushToTalk {
            SettingsSlider(
                setting: .releaseDelay, value: $voice.call.input.releaseDelayMs,
                range: VoiceSettings.releaseDelays, step: 10
            ) { delay in String(localized: "\(Int(delay)) ms") }
            SettingsChoice(setting: .talkSide, value: $voice.talkSide) { $0.name }
        } else {
            Toggle(isOn: $voice.call.input.automaticSensitivity) {
                SettingsLabel(Setting.automaticSensitivity.name, line: automaticLine)
            }
            .settingsRow(.automaticSensitivity)
            if !voice.call.input.automaticSensitivity {
                SettingsSlider(
                    setting: .sensitivity, value: $voice.call.input.sensitivityDbov,
                    range: VoiceSettings.sensitivities, step: 1
                ) { level in String(localized: "\(Int(level)) dB") }
            }
        }
    }

    /// Without something that knows speech, everything is sent.
    private var automaticLine: String? {
        support.speechDetection
            ? Setting.automaticSensitivity.line
            : String(localized: "Not available on this phone. Turn off to set a level by hand.")
    }
}

extension Setting {
    /// Whether its row is on its page now. Some of those of calls depend on others, or on the engine.
    func isShown(in model: AppModel) -> Bool {
        let call = model.callSettings
        return switch self {
        case .microphoneLevel, .testsMicrophone, .testSound: model.client.deviceTests() != nil
        case .testsCamera: model.client.deviceTests() != nil
        case .cameraBackdrop, .cameraQuality: model.backdrops.isAvailable
        case .blurStrength: model.backdrops.chosen == .blur
        case .noiseSuppression, .echoCancellation: model.audioSupport.processing
        case .noiseLevel: model.audioSupport.processing && call.noiseSuppression
        case .releaseDelay, .talkSide: call.input.mode == .pushToTalk
        case .automaticSensitivity: call.input.mode != .pushToTalk
        case .sensitivity: model.settings.voice.threshold != nil
        default: true
        }
    }
}

extension FfiInputMode {
    fileprivate var name: String {
        switch self {
        case .pushToTalk: String(localized: "Push to talk")
        case .voiceActivity, .unrecognized: String(localized: "Voice activity")
        }
    }
}

extension FfiNoiseSuppressionLevel {
    fileprivate var name: String {
        switch self {
        case .low: String(localized: "Low")
        case .moderate: String(localized: "Moderate")
        case .high: String(localized: "High")
        case .veryHigh: String(localized: "Very high")
        }
    }
}

extension VoiceSettings.TalkSide {
    fileprivate var name: String {
        switch self {
        case .right: String(localized: "Right")
        case .left: String(localized: "Left")
        }
    }
}
