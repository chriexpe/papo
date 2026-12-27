//! What new videos are made smaller by. How that is done, and when it is worth it, is the SDK's.

import PapoFFI

public enum CompactVideos: String, CaseIterable, Sendable {
    case off
    /// As large and as smooth as before, where that saves enough.
    case keepQuality
    /// Fewer pictures a second at first, then whatever else it takes.
    case smallerFile

    var level: FfiCompactVideos {
        switch self {
        case .off: .off
        case .keepQuality: .keepQuality
        case .smallerFile: .smaller
        }
    }
}
