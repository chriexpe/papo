//! What the lists have in common in which somebody does something with the people of a server: the search
//! above them, and their rows.

import PapoFFI
import SwiftUI

struct MemberSearchField: View {
    @Binding var query: String

    @FocusState private var isSearching: Bool

    var body: some View {
        Section {
            PickerSearchField(
                prompt: "Name, @username or ID", query: $query, isFocused: $isSearching,
                identifier: "member-search"
            ) {}
            .bareRow()
        }
    }
}

/// The rows of a section.
struct MemberRows<Row: View>: View {
    /// Nil while nobody has said who is in it.
    let people: [FfiMemberItem]?
    /// In place of the rows when there are none.
    let none: LocalizedStringKey
    @ViewBuilder let row: (FfiMemberItem) -> Row

    var body: some View {
        if let people {
            ForEach(people, id: \.id) { person in row(person).settingsRow() }
            if people.isEmpty {
                Text(none).foregroundStyle(Color.papoMuted).settingsRow()
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Loading")
                .settingsRow()
        }
    }
}
