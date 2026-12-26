//! The person's voice in the call that runs: it goes by their settings from the moment that they change
//! them, and by the button that they hold to talk.

import Observation
public import PapoFFI

extension RunningCall {
    /// Has every call follow the settings, one that is joined later as well as the one that runs. Whether
    /// the microphone is on stays as it is: that setting is only about joining. Goes on until the task is
    /// cancelled.
    public func follow(_ settings: DeviceSettings) async {
        var last: (attempt: Attempt?, wanted: FfiCallSettings)?
        for await (attempt, wanted) in Observations({ (self.attempt, settings.voice.call) }) {
            // The call has other news all the time.
            if let last, last == (attempt, wanted) { continue }
            last = (attempt, wanted)
            if attempt != nil { adopt(wanted) }
        }
    }

    /// Changes only what is different, because each change can open the microphone anew. What the call
    /// refuses is still different at the next change, and is tried again with it.
    private func adopt(_ wanted: FfiCallSettings) {
        guard let call = client.activeCall() else { return }
        let current = call.snapshot().settings
        if wanted.inputVolumePercent != current.inputVolumePercent {
            try? call.setInputVolume(percent: wanted.inputVolumePercent)
        }
        if wanted.outputVolumePercent != current.outputVolumePercent {
            try? call.setOutputVolume(percent: wanted.outputVolumePercent)
        }
        if wanted.echoCancellation != current.echoCancellation {
            try? call.setEchoCancellation(on: wanted.echoCancellation)
        }
        if wanted.noiseSuppression != current.noiseSuppression {
            try? call.setNoiseSuppression(on: wanted.noiseSuppression)
        }
        if wanted.noiseSuppressionLevel != current.noiseSuppressionLevel {
            try? call.setNoiseSuppressionLevel(level: wanted.noiseSuppressionLevel)
        }
        if wanted.input != current.input {
            try? call.setInput(input: wanted.input)
        }
    }

    private var attempt: Attempt? {
        if case .running(let call) = standing { call.id } else { nil }
    }

    // MARK: - Hold to talk

    public enum Talking: Equatable, Sendable {
        /// Nobody hears the person.
        case waiting
        /// The microphone is sent: while they hold the button, and for the release delay after that.
        case sending
    }

    /// Nil while there is nothing to hold: outside a call, with the microphone off, and when speaking is
    /// enough.
    public var talking: Talking? {
        if case .running(let call) = standing { call.talking } else { nil }
    }

    public func holdToTalk() {
        try? client.activeCall()?.pressPushToTalk(source: talkButton)
    }

    /// The last word is still sent, for the release delay.
    public func letGoOfTalk() {
        try? client.activeCall()?.releasePushToTalk(source: talkButton)
    }

    /// Something else ended the hold, such as another app that came to the front. Nothing more is sent.
    public func loseHoldOfTalk() {
        try? client.activeCall()?.cancelPushToTalk(source: talkButton)
    }
}

/// The SDK counts who holds. The app has one button for it.
private let talkButton: UInt64 = 1

extension FfiActiveCallData {
    var talking: RunningCall.Talking? {
        guard settings.input.mode == .pushToTalk, settings.audio == .live else { return nil }
        return microphoneTransmission == .sending ? .sending : .waiting
    }
}
