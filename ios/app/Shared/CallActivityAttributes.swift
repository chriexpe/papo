//! What the card on the lock screen and the Dynamic Island know of a call. The app writes it, the widgets
//! draw it; iOS keeps it in between and takes at most 4 KB.

import ActivityKit

nonisolated struct CallActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        /// Who talks, how many there are or what is wrong, in the person's language.
        var line: String
        var isTroubled: Bool
        /// Whether the others can hear the person.
        var isHeard: Bool
    }

    let channel: String
}
