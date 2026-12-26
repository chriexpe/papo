//! What a person chose about calls on this iPhone, and how that is stored: their microphone, the
//! volumes, and what they press to talk. The defaults are the SDK's.

public import PapoFFI

public struct VoiceSettings: Equatable, Sendable {
    /// At which edge of the screen the button is that is held to talk.
    public enum TalkSide: String, CaseIterable, Sendable {
        case right, left
    }

    /// With what a call is joined. The microphone is on, unless `joinsWithoutMicrophone`.
    public var call: FfiCallSettings
    public var talkSide = TalkSide.right

    /// In percent. 100 leaves the sound as it is.
    public static let volumes: ClosedRange<UInt16> = 0...200
    /// In dBov. The SDK goes further down, where a microphone gives nothing but silence.
    public static let sensitivities: ClosedRange<Int8> = -60...0
    /// In milliseconds. The SDK allows no more.
    public static let releaseDelays: ClosedRange<UInt16> = 0...1000

    public init() {
        call = defaultCallSettings()
        call.audio = .live
    }

    public var joinsWithoutMicrophone: Bool {
        get { call.audio != .live }
        set { call.audio = newValue ? .micOff : .live }
    }

    /// Under which level nothing is sent, in dBov. Nil while something else decides what is.
    public var threshold: Int8? {
        let input = call.input
        return input.mode == .voiceActivity && !input.automaticSensitivity
            ? input.sensitivityDbov : nil
    }

    /// How far along a scale from the lowest sensitivity to the highest a level is, from 0 to 1.
    public static func share(ofLevel dbov: Int8) -> Double {
        let floor = Double(sensitivities.lowerBound)
        return min(max((Double(dbov) - floor) / -floor, 0), 1)
    }
}

extension FfiInputMode {
    /// Those that a person can choose, in the settings' order.
    public static let all: [FfiInputMode] = [.voiceActivity, .pushToTalk]
}

extension FfiNoiseSuppressionLevel {
    /// From the lightest to the strongest.
    public static let all: [FfiNoiseSuppressionLevel] = [.low, .moderate, .high, .veryHigh]
}

// MARK: - Stored

extension VoiceSettings {
    /// As a property list, with nothing in it that is as the SDK has it: who never chose something
    /// gets a better default with a later version. The names stay as they are once a version is out.
    var stored: [String: Any] {
        let defaults = VoiceSettings().values
        return values.filter { $0.value != defaults[$0.key] }.mapValues(\.base)
    }

    private var values: [String: AnyHashable] {
        [
            "inputVolume": Int(call.inputVolumePercent),
            "outputVolume": Int(call.outputVolumePercent),
            "cancelsEcho": call.echoCancellation,
            "suppressesNoise": call.noiseSuppression,
            "noiseLevel": call.noiseSuppressionLevel.storedName,
            "pushesToTalk": call.input.mode == .pushToTalk,
            "automaticSensitivity": call.input.automaticSensitivity,
            "sensitivity": Int(call.input.sensitivityDbov),
            "releaseDelay": Int(call.input.releaseDelayMs),
            "joinsWithoutMicrophone": joinsWithoutMicrophone,
            "talkSide": talkSide.rawValue,
        ]
    }

    /// What is missing or is something else keeps its default. A number that is too large or too small
    /// becomes the nearest one that can be chosen.
    init(stored: [String: Any]) {
        self.init()
        func number<Number: FixedWidthInteger>(
            _ name: String, in range: ClosedRange<Number>, or usual: Number
        ) -> Number {
            guard let number = stored[name] as? Int else { return usual }
            return Number(min(max(number, Int(range.lowerBound)), Int(range.upperBound)))
        }
        func isOn(_ name: String, or usual: Bool) -> Bool { stored[name] as? Bool ?? usual }

        call.inputVolumePercent = number(
            "inputVolume", in: Self.volumes, or: call.inputVolumePercent)
        call.outputVolumePercent = number(
            "outputVolume", in: Self.volumes, or: call.outputVolumePercent)
        call.echoCancellation = isOn("cancelsEcho", or: call.echoCancellation)
        call.noiseSuppression = isOn("suppressesNoise", or: call.noiseSuppression)
        call.noiseSuppressionLevel =
            FfiNoiseSuppressionLevel.all.first { $0.storedName == stored["noiseLevel"] as? String }
            ?? call.noiseSuppressionLevel
        call.input.mode =
            isOn("pushesToTalk", or: call.input.mode == .pushToTalk) ? .pushToTalk : .voiceActivity
        call.input.automaticSensitivity = isOn(
            "automaticSensitivity", or: call.input.automaticSensitivity)
        call.input.sensitivityDbov = number(
            "sensitivity", in: Self.sensitivities, or: call.input.sensitivityDbov)
        call.input.releaseDelayMs = number(
            "releaseDelay", in: Self.releaseDelays, or: call.input.releaseDelayMs)
        joinsWithoutMicrophone = isOn("joinsWithoutMicrophone", or: joinsWithoutMicrophone)
        talkSide =
            (stored["talkSide"] as? String).flatMap(TalkSide.init(rawValue:)) ?? talkSide
    }
}

extension FfiNoiseSuppressionLevel {
    fileprivate var storedName: String {
        switch self {
        case .low: "low"
        case .moderate: "moderate"
        case .high: "high"
        case .veryHigh: "veryHigh"
        }
    }
}
