//! Whether the person has the app open. iOS takes the video encoder away once they leave it, so what was
//! being encoded then has to begin again when they are back.

@MainActor
public final class AppAttendance {
    /// How many times the person left. What began before the last time may have been cut off.
    private var timesLeft = 0
    private var isAway = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    public init() {}

    /// For `wasLeft(since:)`. What begins while the person is away counts as cut off by that.
    var mark: Int { isAway ? timesLeft - 1 : timesLeft }

    /// Whether the person has been away since `mark`.
    func wasLeft(since mark: Int) -> Bool { timesLeft != mark }

    public func left() {
        guard !isAway else { return }
        isAway = true
        timesLeft += 1
    }

    public func returned() {
        isAway = false
        let waiting = waiting
        self.waiting = []
        for one in waiting { one.resume() }
    }

    /// Returns at once while the app is open.
    func untilReturned() async {
        guard isAway else { return }
        await withCheckedContinuation { waiting.append($0) }
    }
}
