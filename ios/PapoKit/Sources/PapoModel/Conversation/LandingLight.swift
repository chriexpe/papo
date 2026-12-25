//! The light on the message that a jump landed on, which goes out by itself after a moment.

import Observation

@MainActor
@Observable
final class LandingLight {
    /// The message it is on; nil while there is none.
    private(set) var messageId: String?

    @ObservationIgnored private var goingOut: Task<Void, Never>?

    /// Moves it here from wherever it was.
    func fall(on messageId: String) {
        goingOut?.cancel()
        self.messageId = messageId
        goingOut = Task {
            guard (try? await Task.sleep(for: .milliseconds(1800))) != nil else { return }
            self.messageId = nil
        }
    }

    func goOut() {
        goingOut?.cancel()
        messageId = nil
    }
}
