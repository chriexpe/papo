//! The time that iOS gives the app after it was left, about half a minute. Without asking for it,
//! the app is suspended within seconds.

import UIKit

@MainActor
final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    /// Runs `work`, and cancels it when the time is over.
    static func finish(_ work: @escaping @MainActor () async -> Void) {
        let time = BackgroundTime()
        let working = Task {
            await work()
            time.end()
        }
        time.id = UIApplication.shared.beginBackgroundTask {
            working.cancel()
            // Not once the work has stopped: iOS closes an app that is late with this.
            time.end()
        }
    }

    private func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
