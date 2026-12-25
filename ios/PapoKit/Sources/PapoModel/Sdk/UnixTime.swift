//! The clock as the SDK takes it: microseconds since 1 January 1970.

import Foundation

extension Int64 {
    /// By this device's clock.
    static var unixMicrosecondsNow: Int64 { Date.now.unixMicroseconds }
}

extension Date {
    init(unixMicroseconds: Int64) {
        self.init(timeIntervalSince1970: Double(unixMicroseconds) / 1_000_000)
    }

    var unixMicroseconds: Int64 { Int64(timeIntervalSince1970 * 1_000_000) }
}
