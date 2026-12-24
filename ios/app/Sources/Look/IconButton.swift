//! Papo's own icons as buttons.

import SwiftUI

/// An icon with a full-size touch target. The label is what VoiceOver says.
struct IconButton: View {
    let icon: String
    let label: LocalizedStringKey
    let action: () -> Void

    init(_ icon: String, _ label: LocalizedStringKey, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(icon)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
