//! Apple's full page over the app, on which something is cut before it is sent or saved. A drag on it
//! must not pull it away as it would a panel.

import SwiftUI

struct EditorPage<Content: View>: View {
    let title: String
    /// Nil while there is nothing to save. The page closes after it.
    let save: (() -> Void)?
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The same in both looks: it is about the picture.
                .background { Color.black.ignoresSafeArea() }
                .navigationTitle(Text(verbatim: title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        PanelCloseButton { dismiss() }
                    }
                    if let save {
                        ToolbarItem(placement: .confirmationAction) { saveButton(save) }
                    }
                }
        }
        .preferredColorScheme(.dark)
        .accessibilityAction(.escape) { dismiss() }
    }

    private func saveButton(_ save: @escaping () -> Void) -> some View {
        Button(role: .confirm) {
            save()
            dismiss()
        }
        .accessibilityLabel("Save")
        .accessibilityIdentifier("save-picture")
    }
}
