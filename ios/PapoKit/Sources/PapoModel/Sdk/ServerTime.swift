//! The moments that a server names in its answers.

import Foundation

extension Date {
    /// Nil when nobody can read `text` as a date.
    init?(served text: String) {
        // The parser takes no more than three digits of a second's parts, and the server writes six.
        let whole = text.replacing(/\.\d+/, with: "")
        guard let date = try? Date(whole, strategy: .iso8601) else { return nil }
        self = date
    }
}
