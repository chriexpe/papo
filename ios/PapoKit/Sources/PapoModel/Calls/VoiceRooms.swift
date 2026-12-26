//! Who sits in the voice channels of an account, and whether the account may join them. The call that
//! the person is in is `RunningCall`'s, which knows more of its people.

public import Observation
public import PapoFFI

/// The voice channels of one exact session. Another session gets a fresh object.
@MainActor
@Observable
public final class VoiceRooms {
    private var rooms: [String: CallPeople] = [:]
    private var access: [String: FfiVoiceCapability] = [:]

    init() {}

    /// Nil when nobody is known to be there.
    public subscript(channelId: String) -> CallPeople? { rooms[channelId] }

    /// Unknown without a connection.
    public func access(to channelId: String) -> FfiVoiceCapability {
        access[channelId] ?? .unknown
    }

    /// Follows them until the session ends or the task is cancelled. Nobody is known to be anywhere
    /// after that.
    func follow(_ session: FfiSession) async throws {
        defer { (rooms, access) = ([:], [:]) }
        let you = session.account().userId
        try await PapoModel.follow(session.subscribeCalls()) { self.show($0, to: you) }
    }

    private func show(_ calls: FfiCallView, to you: String) {
        let byChannel = Dictionary(
            calls.rooms.map { ($0.channelId(), $0) }, uniquingKeysWith: { first, _ in first })
        let gone = rooms.keys.filter { byChannel[$0] == nil }
        for channelId in gone { rooms[channelId] = nil }
        for (channelId, room) in byChannel {
            let people = rooms[channelId] ?? CallPeople()
            people.show(room, to: you)
            if rooms[channelId] == nil { rooms[channelId] = people }
        }
        let access = Dictionary(
            calls.voiceAccess.map { ($0.channelId, $0.capability) },
            uniquingKeysWith: { first, _ in first })
        if self.access != access { self.access = access }
    }
}

extension FfiCallViewSubscription: SdkSubscription {}
