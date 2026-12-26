//! Who is in one call or one voice channel, and who talks there at this moment. The SDK says both, and
//! for how long a ring stays; this asks again when a ring ends without any news.

public import Observation
public import PapoFFI

/// The people of one call or room, for as long as it is shown.
@MainActor
@Observable
public final class CallPeople {
    /// The account's own person last. Nobody moves while talking.
    public private(set) var people: [FfiCallPerson] = []
    /// Who talks, then who did a moment ago. Never the account's own person.
    public private(set) var recent: [FfiCallPerson] = []

    private enum Source {
        case call(FfiActiveCallView)
        case room(FfiVoiceRoomView, you: String)
    }

    @ObservationIgnored private let talkers = FfiTalkers()
    @ObservationIgnored private var source: Source?
    @ObservationIgnored private var nextLook: Task<Void, Never>?

    public init() {}

    isolated deinit { nextLook?.cancel() }

    /// As a list of them: those who talk first, then by name.
    public var listed: [FfiCallPerson] {
        // Follows the changes of `people`, which it is another order of.
        guard !people.isEmpty else { return [] }
        return read(in: .listed)
    }

    func show(_ call: FfiActiveCallView) { show(.call(call)) }

    /// `you` is the person of the account that sees the room.
    func show(_ room: FfiVoiceRoomView, to you: String) { show(.room(room, you: you)) }

    func clear() {
        (source, people, recent) = (nil, [], [])
        nextLook?.cancel()
    }

    private func show(_ source: Source) {
        self.source = source
        let talkers =
            switch source {
            case .call(let call): talkers.observeActive(active: call)
            case .room(let room, _): talkers.observeRoom(room: room)
            }
        take(talkers)
    }

    private func take(_ talkers: FfiTalkerView) {
        let now = read(in: .steady)
        // The SDK tells of much that nobody sees here.
        if people != now { people = now }
        let byId = Dictionary(now.map { ($0.userId, $0) }, uniquingKeysWith: { first, _ in first })
        let recent = talkers.recent.compactMap { byId[$0] }
        if self.recent != recent { self.recent = recent }
        nextLook?.cancel()
        nextLook = talkers.nextChangeMs.map { delay in
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, let self else { return }
                take(self.talkers.snapshot())
            }
        }
    }

    private func read(in order: FfiPeopleOrder) -> [FfiCallPerson] {
        switch source {
        case .call(let call): talkers.peopleInCall(active: call, order: order)
        case .room(let room, let you):
            (try? talkers.peopleInRoom(room: room, you: you, order: order)) ?? []
        case nil: []
        }
    }
}
