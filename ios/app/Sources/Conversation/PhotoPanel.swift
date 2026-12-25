//! Apple's own photo picker inside Papo's panel. It runs outside the app, which sees nothing but
//! what is picked, so iOS asks for no permission. Nothing goes into the message before the person
//! adds it.

import PapoModel
import PhotosUI
import SwiftUI

struct PhotoPanel: View {
    let composer: Composer

    @Environment(\.dismiss) private var dismiss
    /// How many more files the message could take when the panel opened. What is added takes the
    /// room while the panel still slides away.
    @State private var room: Int
    @State private var picked: [PhotosPickerItem] = []

    init(composer: Composer) {
        self.composer = composer
        _room = State(initialValue: composer.attachmentRoom)
    }

    var body: some View {
        Panel(title: "Photos and videos") {
            PhotosPicker(
                "Photos and videos", selection: $picked, maxSelectionCount: room,
                // Inside a panel nobody hears of the picker's own Cancel and Add, so the panel has
                // both, and learns of every tap.
                selectionBehavior: .continuousAndOrdered,
                // Papo shows a photo in the iPhone's own format as a file, on every device.
                preferredItemEncoding: .compatible
            )
            .photosPickerStyle(.inline)
            .photosPickerDisabledCapabilities(.selectionActions)
            .ignoresSafeArea(edges: .bottom)
            .toolbar {
                if !picked.isEmpty {
                    ToolbarItem(placement: .confirmationAction) { addButton }
                }
            }
        }
    }

    private var addButton: some View {
        Button(role: .confirm) {
            composer.attach(picked)
            dismiss()
        }
        .accessibilityLabel("Add")
        .accessibilityIdentifier("add-photos")
    }
}
