//! One row of a conversation, whatever its kind. Its height follows from the row, the width and the
//! text size alone, so a list can keep it: pictures get their room before they load. Only a gap at the
//! newest end grows, once its messages cannot be loaded. The space between rows is part of them, and
//! the list adds none.
//!
//! It needs the `AppModel` in its environment, which the cells of the list do not inherit. What opens
//! when it is held is the list's to show.

import PapoFFI
import PapoModel
import SwiftUI

struct TimelineRowView: View {
    let row: TimelineRow
    /// Whether the message goes on in the group of the one above, without its author again.
    let continuesGroup: Bool
    let showsNewLine: Bool
    let account: OpenAccount
    let actions: MessageActions

    var body: some View {
        VStack(spacing: 0) {
            if showsNewLine { NewMessagesDivider() }
            content
        }
        // A list uses the same views again for other rows, and those start afresh.
        .id(row.id)
        // Nor do such cells inherit the app's tint.
        .tint(.papoLink)
    }

    @ViewBuilder private var content: some View {
        switch row.content {
        case .message(let message):
            MessageRowView(
                row: message, continuesGroup: continuesGroup, account: account, actions: actions)
        case .day(let day):
            DayHeading(day: day)
        case .marker:
            marker
        }
    }

    @ViewBuilder private var marker: some View {
        switch row.id {
        case .gap(let gap):
            HistoryGapRow(notice: actions.gapNotice(gap)) { actions.retryGap(gap) }
        case .loading(let direction) where actions.showsLoading(direction):
            LoadingRow()
        case .loading:
            nothing
        case .unread:
            // The "New messages" line stands for it, where the conversation says.
            nothing
        case .message, .unsent, .day, .unknown:
            UnknownRow()
        }
    }

    private var nothing: some View {
        Color.clear.frame(height: 0).accessibilityHidden(true)
    }
}
