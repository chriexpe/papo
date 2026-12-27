//! Where a sound is while it plays: its two times as text, and where a finger or a step leads. Playing
//! it is the app's.

public import Foundation

public struct SoundClock: Equatable, Sendable {
    public let lengthSeconds: Double
    /// From 0 to the length.
    public let placeSeconds: Double

    /// A place outside the sound becomes the end that is nearer.
    public init(placeSeconds: Double, lengthSeconds: Double) {
        self.lengthSeconds = max(lengthSeconds, 0)
        self.placeSeconds = min(max(placeSeconds, 0), self.lengthSeconds)
    }

    /// How much of the sound was heard, from 0 to 1.
    public var share: Double { lengthSeconds > 0 ? placeSeconds / lengthSeconds : 0 }

    /// The clock at this share of the sound.
    public func moved(toShare share: Double) -> SoundClock {
        SoundClock(placeSeconds: share * lengthSeconds, lengthSeconds: lengthSeconds)
    }

    public func moved(bySeconds seconds: Double) -> SoundClock {
        SoundClock(placeSeconds: placeSeconds + seconds, lengthSeconds: lengthSeconds)
    }

    /// As on a player: "0:09", and with hours only for a sound that has them.
    public func place(in locale: Locale = .current) -> String { text(placeSeconds, locale) }

    /// How long something lasts, written in the same way.
    public static func length(ofSeconds seconds: Int, in locale: Locale = .current) -> String {
        SoundClock(placeSeconds: 0, lengthSeconds: Double(seconds)).length(in: locale)
    }

    /// How long something lasts, for VoiceOver.
    public static func spoken(ofSeconds seconds: Double) -> String {
        Duration.seconds(seconds.rounded(.down))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    public func length(in locale: Locale = .current) -> String { text(lengthSeconds, locale) }

    /// Only full seconds count, as on a clock.
    private func text(_ seconds: Double, _ locale: Locale) -> String {
        let hasHours = lengthSeconds >= 3600
        let pattern: Duration.TimeFormatStyle.Pattern =
            hasHours
            ? .hourMinuteSecond(padHourToLength: 1, roundFractionalSeconds: .down)
            : .minuteSecond(padMinuteToLength: 1, roundFractionalSeconds: .down)
        return Duration.seconds(seconds).formatted(.time(pattern: pattern).locale(locale))
    }
}
