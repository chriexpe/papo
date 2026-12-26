//! What was chosen about calls is stored, and what was not follows the SDK.

import PapoFFI
import Testing

@testable import PapoModel

struct VoiceSettingsTests {
    @Test func aCallIsJoinedWithTheMicrophoneOnAndTheSdksDefaults() {
        let settings = VoiceSettings()
        #expect(settings.call.audio == .live && !settings.call.cameraOn)
        #expect(!settings.joinsWithoutMicrophone && settings.talkSide == .right)
        var joined = settings.call
        joined.audio = defaultCallSettings().audio
        #expect(joined == defaultCallSettings())
    }

    @Test func onlyWhatWasChosenIsStored() {
        var settings = VoiceSettings()
        #expect(settings.stored.isEmpty)
        settings.call.input.mode = .pushToTalk
        #expect(Array(settings.stored.keys) == ["pushesToTalk"])
        settings.call.input.mode = .voiceActivity
        #expect(settings.stored.isEmpty)
    }

    @Test func everyChoiceComesBack() {
        var settings = VoiceSettings()
        settings.call.inputVolumePercent = 65
        settings.call.outputVolumePercent = 150
        settings.call.echoCancellation = false
        settings.call.noiseSuppression = false
        settings.call.noiseSuppressionLevel = .veryHigh
        settings.call.input = FfiInputSettings(
            mode: .pushToTalk, automaticSensitivity: false, sensitivityDbov: -31,
            releaseDelayMs: 440)
        settings.joinsWithoutMicrophone = true
        settings.talkSide = .left
        #expect(settings.stored.count == 11)
        #expect(VoiceSettings(stored: settings.stored) == settings)
    }

    @Test func whatCannotBeChosenIsNotTakenOver() {
        let settings = VoiceSettings(stored: [
            "inputVolume": 900, "outputVolume": -4, "sensitivity": -127, "releaseDelay": "long",
            "noiseLevel": "deafening", "talkSide": 3, "cancelsEcho": "no",
        ])
        let usual = VoiceSettings()
        #expect(settings.call.inputVolumePercent == 200 && settings.call.outputVolumePercent == 0)
        #expect(settings.call.input.sensitivityDbov == -60)
        #expect(settings.call.input.releaseDelayMs == usual.call.input.releaseDelayMs)
        #expect(settings.call.noiseSuppressionLevel == usual.call.noiseSuppressionLevel)
        #expect(settings.talkSide == .right && settings.call.echoCancellation)
    }

    @Test func thereIsAThresholdOnlyWhereItDecides() {
        var settings = VoiceSettings()
        #expect(settings.threshold == nil)
        settings.call.input.automaticSensitivity = false
        #expect(settings.threshold == settings.call.input.sensitivityDbov)
        settings.call.input.mode = .pushToTalk
        #expect(settings.threshold == nil)
    }

    @Test(arguments: [(-127, 0), (-60, 0), (-30, 0.5), (0, 1)] as [(Int8, Double)])
    func aLevelFillsItsShareOfTheMeter(level: Int8, share: Double) {
        #expect(VoiceSettings.share(ofLevel: level) == share)
    }
}
