//! Where something is typed to find it in a panel: the name of an emoji, or what a GIF shows.

import SwiftUI

struct PickerSearchField<Mark: View>: View {
    let prompt: LocalizedStringKey
    @Binding var query: String
    let isFocused: FocusState<Bool>.Binding
    /// For the tests. The button that clears it adds a word.
    let identifier: String
    /// Whose search it is, at the end of the field.
    @ViewBuilder let mark: Mark

    var body: some View {
        HStack(spacing: 8) {
            Image("search")
                .resizable()
                .frame(width: 20, height: 20)
                .foregroundStyle(Color.papoMuted)
                .accessibilityHidden(true)
            TextField(prompt, text: $query, prompt: Text(prompt).foregroundStyle(Color.papoMuted))
                .accessibilityLabel(Text(prompt))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused(isFocused)
                .accessibilityIdentifier(identifier)
            if !query.isEmpty {
                IconButton("x", "Clear search") { query = "" }
                    .foregroundStyle(Color.papoMuted)
                    .accessibilityIdentifier("\(identifier)-clear")
            }
            mark
        }
        .padding(.leading, 12)
        .frame(minHeight: 44)
        .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
        .contentShape(.rect)
        // The text itself is lower than a finger needs, so a tap beside it counts too.
        .onTapGesture { isFocused.wrappedValue = true }
    }
}
