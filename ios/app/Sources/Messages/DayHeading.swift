//! The day above its first message.

import PapoModel
import SwiftUI

struct DayHeading: View {
    /// Since 1 January 1970.
    let day: Int64

    var body: some View {
        // Today becomes yesterday while the conversation is open.
        TimelineView(.everyMinute) { context in
            Text(verbatim: DayLabel(day: day, now: context.date).words)
        }
        .font(.subheadline)
        .foregroundStyle(Color.papoMuted)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(16)
        .accessibilityAddTraits(.isHeader)
    }
}

extension DayLabel {
    var words: String {
        switch self {
        case .today: String(localized: "Today")
        case .yesterday: String(localized: "Yesterday")
        case .date(let midnight): midnight.formatted(Self.date)
        }
    }

    private static let date = Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt)
}
