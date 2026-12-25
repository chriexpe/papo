//! When a channel's mute ends, as the line that says so tells it apart.

public import Foundation

public enum MuteEnd: Equatable, Sendable {
    /// Not by itself.
    case never
    case today(Date)
    case tomorrow(Date)
    case later(Date)
}

extension ChannelMute {
    /// `calendar` says in which time zone the person is.
    public func end(now: Date, calendar: Calendar = .current) -> MuteEnd {
        guard case .until(let end) = self else { return .never }
        switch DayLabel.day(of: end, calendar) - DayLabel.day(of: now, calendar) {
        // One that is over goes in a moment.
        case ...0: return .today(end)
        case 1: return .tomorrow(end)
        default: return .later(end)
        }
    }
}
