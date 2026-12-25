//! Activity: the notifications of every account, in one list. Nothing tells the app of a new one, so
//! the list is read again whenever it opens, when the app comes back, and when it is pulled down.

import PapoModel
import SwiftUI

struct ActivityScreen: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ActivityFilter.all

    var body: some View {
        PlaceScreen {
            HStack(spacing: 0) {
                PlaceName("Activity")
                MarkAllReadButton().padding(.trailing, 5)
            }
        } content: {
            if let trouble = model.activity.trouble {
                // Every start connects first.
                WhenSlow {
                    ConnectionBanner(trouble: trouble) { model.accounts.reconnectAll() }
                }
            }
            FilterPicker(filter: $filter)
            let content = model.activity.content(filter)
            list(content)
            OlderActivity().id(End(filter: filter, rows: content.count))
        }
        .refreshable { await model.refreshActivity() }
        .task { await model.activity.reload() }
    }

    /// What the end of the list is the end of.
    private struct End: Hashable {
        let filter: ActivityFilter
        let rows: Int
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

/// Which notifications show. The others stay loaded and count on the tab.
private struct FilterPicker: View {
    @Binding var filter: ActivityFilter

    var body: some View {
        Picker(selection: $filter) {
            Text("All").tag(ActivityFilter.all)
            Text("Mentions").tag(ActivityFilter.mentions)
            Text("Direct").tag(ActivityFilter.direct)
        } label: {
            Text("Notifications to show")
        }
        .pickerStyle(.segmented)
        .padding(.top, 8)
    }
}

private struct MarkAllReadButton: View {
    @Environment(AppModel.self) private var model
    @State private var isMarking = false

    var body: some View {
        let hasUnread = model.activity.badge.hasUnread
        if isMarking {
            ProgressView()
                .controlSize(.small)
                .frame(width: 44, height: 44)
                .accessibilityLabel("Mark all as read")
        } else {
            IconButton("check-all", "Mark all as read") {
                isMarking = true
                Task {
                    await model.markActivityRead()
                    isMarking = false
                }
            }
            .foregroundStyle(hasUnread ? Color.primary : .papoMuted)
            .disabled(!hasUnread)
            // Nobody can mark those that the app does not know of.
            .accessibilityHint("Marks the notifications that are loaded so far.")
            .accessibilityIdentifier("mark-all-read")
        }
    }
}

extension ActivityContent {
    /// Of rows.
    fileprivate var count: Int {
        guard case .days(let days) = self else { return 0 }
        return days.reduce(0) { $0 + $1.rows.count }
    }
}
