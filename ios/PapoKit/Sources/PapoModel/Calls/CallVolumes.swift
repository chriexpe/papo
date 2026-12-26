//! How loud each person is for whoever uses this iPhone, in every call that they are in together. It
//! is kept here and never sent to a server.

public import Foundation
public import Observation
public import PapoFFI

/// Muting leaves the volume where it was, for when the person is heard again.
public struct PersonVolume: Equatable, Sendable {
    public static let mostPercent = 200

    public var percent = 100
    public var isMuted = false

    public init(percent: Int = 100, isMuted: Bool = false) {
        self.percent = min(max(percent, 0), Self.mostPercent)
        self.isMuted = isMuted
    }

    fileprivate init(_ playback: FfiPlaybackSettings) {
        self.init(percent: Int(playback.gainPercent), isMuted: playback.muted)
    }
}

@MainActor
@Observable
public final class CallVolumes {
    /// Only of those who are not as loud as everybody is at first.
    private var chosen: [String: PersonVolume]

    /// It stays as it is once a version is out, as do the names inside.
    private static let key = "calls.volumes"

    @ObservationIgnored private let client: FfiClient
    @ObservationIgnored private let store: UserDefaults

    public init(client: FfiClient, store: UserDefaults = .standard) {
        self.client = client
        self.store = store
        chosen = (store.dictionary(forKey: Self.key) ?? [:]).compactMapValues { stored in
            (stored as? [String: Any]).map(PersonVolume.init(stored:))
        }
    }

    /// Of the person with this ID. Counts at once, also in the call that runs.
    public subscript(userId: String) -> PersonVolume {
        get { chosen[userId] ?? PersonVolume() }
        set {
            guard newValue != self[userId] else { return }
            chosen[userId] = newValue == PersonVolume() ? nil : newValue
            store.set(chosen.mapValues(\.stored), forKey: Self.key)
            if let call = client.activeCall() { set(newValue, of: userId, in: call) }
        }
    }

    /// Gives everybody who comes into a call their volume, until the client closes or the task is
    /// cancelled.
    public func follow() async throws {
        try await PapoModel.follow(client.subscribeClientCall()) { view in
            guard case .active(let shown) = view, let call = self.client.activeCall() else {
                return
            }
            for (userId, volume) in self.outstanding(in: shown.data()) {
                self.set(volume, of: userId, in: call)
            }
        }
    }

    /// Who is not as loud as they should be.
    private func outstanding(in call: FfiActiveCallData) -> [(String, PersonVolume)] {
        call.participants.compactMap { person in
            let wanted = self[person.userId]
            guard person.userId != call.account.userId,
                PersonVolume(person.microphonePlayback) != wanted
            else { return nil }
            return (person.userId, wanted)
        }
    }

    /// The call can end at any moment, and then nobody is heard in it.
    private func set(_ volume: PersonVolume, of userId: String, in call: FfiCall) {
        try? call.setPlayback(
            userId: userId, source: .microphone, gainPercent: UInt16(volume.percent),
            muted: volume.isMuted)
    }
}

extension PersonVolume {
    fileprivate var stored: [String: Any] { ["percent": percent, "isMuted": isMuted] }

    fileprivate init(stored: [String: Any]) {
        self.init(
            percent: stored["percent"] as? Int ?? 100, isMuted: stored["isMuted"] as? Bool ?? false)
    }
}
