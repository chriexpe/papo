//! The day above its first message.

import PapoModel
import SwiftUI

struct DayHeading: View {
    /// Since 1 January 1970.
    let day: Int64

    var body: some View {
        // Today becomes yesterday while the conversation is open.
        TimelineView(.everyMinute) { context in
            words(DayLabel(day: day, now: context.date))
        }
        .font(.subheadline)
        .foregroundStyle(Color.papoMuted)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(16)
        .accessibilityAddTraits(.isHeader)
    }

    private func words(_ label: DayLabel) -> Text {
        switch label {
        case .today: Text("Today")
        case .yesterday: Text("Yesterday")
        case .date(let midnight): Text(verbatim: midnight.formatted(Self.date))
        }
    }

    private static let date = Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt)
}
