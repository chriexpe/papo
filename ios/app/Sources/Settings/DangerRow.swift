//! The row of a page of settings that removes what the page is about.

import SwiftUI

/// Whoever uses it asks before anything is removed.
struct DangerRow: View {
    let name: String
    let isChanging: Bool
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            HStack {
                Text(verbatim: name).foregroundStyle(Color.papoDangerText)
                Spacer(minLength: 0)
                if isChanging { ProgressView().accessibilityLabel("Saving…") }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isChanging)
    }
}
