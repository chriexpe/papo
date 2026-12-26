//! What a call says of itself in one line, and whom it shows where there is room for a few. The words
//! are the screens'.

public import PapoFFI

public enum CallLine: Equatable {
    case trouble(FfiCallTrouble)
    /// With how many there are, the account's own person among them.
    case talking(FfiCallPerson, among: Int)
    case here(Int)
    case alone
}

extension RunningCall {
    /// The voice channel that the person is in or on the way to.
    public var place: CallPlace? {
        switch standing {
        case .starting(let place): place
        case .running(let call): call.place
        case .none, .over: nil
        }
    }

    /// Nil without a call.
    public var line: CallLine? {
        switch standing {
        case .none, .over: nil
        case .starting: .trouble(.connecting)
        case .running: trouble.map(CallLine.trouble) ?? people.line
        }
    }

    /// Who is in a voice channel. The call itself knows more of its people than the channel does.
    /// Nil when nobody is known to be there.
    public func people(in place: CallPlace, of rooms: VoiceRooms) -> CallPeople? {
        if self.place == place, !people.people.isEmpty { return people }
        return rooms[place.channelId]
    }
}

extension CallPeople {
    var line: CallLine {
        if let talking = recent.first(where: \.isTalking) {
            return .talking(talking, among: people.count)
        }
        return people.count > 1 ? .here(people.count) : .alone
    }

    /// Those that a short list has room for, and how many more there are.
    public func first(_ count: Int) -> (shown: [FfiCallPerson], more: Int) {
        let shown = Array(people.prefix(count))
        return (shown, people.count - shown.count)
    }
}
