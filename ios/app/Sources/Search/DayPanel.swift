//! The calendar in which the day of a date filter is chosen, in a panel over the search.

import PapoFFI
import PapoModel
import SwiftUI

extension View {
    /// Goes where it stays while the field and what is offered under it change.
    func asksForDay(of search: MessageSearch?) -> some View {
        sheet(item: search.question) { question in
            DayPanel(keyword: question.keyword) { day in search?.choose(day: day) }
        }
    }
}

extension MessageSearch? {
    fileprivate var question: Binding<DayQuestion?> {
        Binding {
            self?.dayQuestion
        } set: { question in
            if question == nil { self?.leaveDay() }
        }
    }
}

private struct DayPanel: View {
    let keyword: FfiSearchKeyword
    let choose: (Date) -> Void

    @State private var day = Date.now

    var body: some View {
        Panel(title: title) {
            ScrollView {
                // No message is newer than today.
                DatePicker(selection: $day, in: ...Date.now, displayedComponents: .date) {
                    Text(title)
                }
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(.horizontal, 16)
                .accessibilityIdentifier("calendar")
            }
            .setsPanelHeight()
            .scrollBounceBehavior(.basedOnSize)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // Closes the panel as well, which is there for as long as the question.
                    Button(role: .confirm) { choose(day) }
                        .accessibilityLabel("Choose")
                        .accessibilityIdentifier("choose-day")
                }
            }
        }
        .tint(.papoLink)
    }

    private var title: LocalizedStringKey {
        switch keyword {
        case .before: "Before a day"
        case .after: "After a day"
        case .during, .from, .in, .has, .mentions: "On a day"
        }
    }
}
