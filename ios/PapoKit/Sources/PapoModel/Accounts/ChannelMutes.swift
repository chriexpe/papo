//! Which of an account's channels are muted on this device, for how long one can be muted, and doing
//! so. The SDK keeps the mutes and ends each on time. What nobody read in a muted channel stays
//! unread: only the notifications and the count of mentions stop.

public import Foundation
public import Observation
public import PapoFFI

/// How long a muted channel stays so.
public enum ChannelMute: Equatable, Sendable {
    /// Until the person ends it.
    case always
    case until(Date)
}

/// How long a channel can be muted for, in the order to offer them.
public enum MuteLength: CaseIterable, Sendable {
    case quarterHour
    case hour
    case eightHours
    case day
    case always

    /// Nil for the one without an end.
    private var seconds: Int64? {
        switch self {
        case .quarterHour: 15 * 60
        case .hour: 60 * 60
        case .eightHours: 8 * 60 * 60
        case .day: 24 * 60 * 60
        case .always: nil
        }
    }

    fileprivate func mute(from now: Date) -> FfiChannelMute {
        guard let seconds else { return .indefinite }
        return .until(expiresAtUs: now.unixMicroseconds + seconds * 1_000_000)
    }
}

/// The mutes of one exact session. Another session gets a fresh one.
@MainActor
@Observable
public final class ChannelMutes {
    private var byChannel: [String: ChannelMute] = [:]

    public init() {}

    /// Nil for a channel that is not muted.
    public subscript(channelId: String) -> ChannelMute? { byChannel[channelId] }

    /// Follows the mutes until the session ends or the task is cancelled.
    public func follow(_ session: FfiSession) async throws {
        let notifications = try session.notifications()
        defer { notifications.release() }
        try await PapoModel.follow(notifications.observeSettings()) { settings in
            self.show(settings.mutes)
        }
    }

    private func show(_ mutes: [FfiChannelMuteSetting]) {
        let known = mutes.map { ($0.channelId, ChannelMute($0.mute)) }
        byChannel = Dictionary(known, uniquingKeysWith: { first, _ in first })
    }
}

extension OpenAccount {
    /// Mutes a channel, also one that is muted already. It is stored on this device once this
    /// returns. `now` is this device's clock.
    public func mute(channelId: String, for length: MuteLength, from now: Date) async throws {
        try await setMute(length.mute(from: now), of: channelId)
    }

    public func unmute(channelId: String) async throws {
        try await setMute(nil, of: channelId)
    }

    private func setMute(_ mute: FfiChannelMute?, of channelId: String) async throws {
        let notifications = try session.notifications()
        defer { notifications.release() }
        try await notifications.setChannelMute(channelId: channelId, mute: mute)
    }
}

extension ChannelMute {
    fileprivate init(_ mute: FfiChannelMute) {
        switch mute {
        case .until(let end): self = .until(Date(unixMicroseconds: end))
        // One that this app does not know has no end that it could name.
        case .indefinite, .unsupported: self = .always
        }
    }
}

extension FfiNotificationSettingsSubscription: SdkSubscription {}
