//! In the place of the send button while a message is edited. It is there from the start, and turns
//! while the edit goes into the outbox.

import SwiftUI

struct SaveButton: View {
    let isReady: Bool
    let isSaving: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SendingFace(icon: "check", isBusy: isSaving)
        }
        .buttonStyle(.plain)
        .disabled(!isReady)
        .accessibilityLabel(isSaving ? "Saving…" : "Save edit")
        .accessibilityIdentifier("save-edit")
    }
}
