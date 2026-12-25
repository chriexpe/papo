//! Activity: the notifications of every account, in one list. Nothing tells the app of a new one, so
//! the list is read again whenever it opens and when the app comes back.

import PapoModel
import SwiftUI

struct ActivityScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PlaceScreen {
            PlaceName("Activity")
        } content: {
            if let trouble = model.activity.trouble {
                // Every start connects first.
                WhenSlow {
                    ConnectionBanner(trouble: trouble) { model.accounts.reconnectAll() }
                }
            }
            let content = model.activity.content(.all)
            list(content)
            OlderActivity().id(content.count)
        }
        .task { await model.activity.reload() }
    }

    @ViewBuilder private func list(_ content: ActivityContent) -> some View {
        switch content {
        case .loading:
            WhenSlow {
                ProgressView()
                    .accessibilityLabel("Loading notifications")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 48)
            }
        case .waiting:
            WhenSlow {
                Notice("Notifications from your signed-in servers will appear here.", icon: "bell")
                    .padding(.top, 48)
            }
        case .empty:
            Notice(
                "All quiet for now",
                detail: "Notifications from your signed-in servers will appear here.", icon: "bell"
            )
            .padding(.top, 48)
        case .days(let days):
            ForEach(days) { day in
                // Today becomes yesterday while the list is open.
                TimelineView(.everyMinute) { context in
                    SectionName(DayLabel(day: day.id, now: context.date).words)
                }
                ForEach(day.rows) { row in ActivityRow(row: row) }
            }
        }
    }
}

extension ActivityContent {
    fileprivate var count: Int {
        guard case .days(let days) = self else { return 0 }
        return days.reduce(0) { $0 + $1.rows.count }
    }
}
