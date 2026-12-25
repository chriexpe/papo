//! Where the name of an emoji is typed to find it.

import SwiftUI

struct EmojiSearchField: View {
    @Binding var query: String
    let isFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image("search")
                .resizable()
                .frame(width: 20, height: 20)
                .foregroundStyle(Color.papoMuted)
                .accessibilityHidden(true)
            TextField(
                "Search emoji", text: $query,
                prompt: Text("Search emoji").foregroundStyle(Color.papoMuted)
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused(isFocused)
            .accessibilityIdentifier("emoji-search")
            if !query.isEmpty {
                IconButton("x", "Clear search") { query = "" }
                    .foregroundStyle(Color.papoMuted)
                    .accessibilityIdentifier("emoji-search-clear")
            }
        }
        .padding(.leading, 12)
        .frame(minHeight: 44)
        .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
        .contentShape(.rect)
        // The text itself is lower than a finger needs, so a tap beside it counts too.
        .onTapGesture { isFocused.wrappedValue = true }
    }
}
