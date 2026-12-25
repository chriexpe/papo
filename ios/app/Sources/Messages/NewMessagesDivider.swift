//! The line above the first message that is new to the reader.

import SwiftUI

/// In the list's cells, which do not inherit the app's tint.
struct NewMessagesDivider: View {
    var body: some View {
        HStack(spacing: 10) {
            line
            Text("New messages")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.papoLink)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(Color.papoLink.opacity(0.14), in: .capsule)
                .fixedSize()
            line
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("new-messages")
    }

    private var line: some View {
        Rectangle().fill(Color.papoLink.opacity(0.45)).frame(height: 1)
    }
}
