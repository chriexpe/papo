//! The clock as the SDK takes it.

import Foundation

extension Int64 {
    /// Microseconds since 1 January 1970 by this device's clock.
    static var unixMicrosecondsNow: Int64 {
        Int64(Date.now.timeIntervalSince1970 * 1_000_000)
    }
}
