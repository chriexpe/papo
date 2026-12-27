//! The button beside the field that puts files into the message. A tap opens the panel in which photos
//! and videos are picked. Holding it offers the other places too, and to write a card, in a menu above the
//! composer.

import PapoModel
import SwiftUI

struct AttachButton: View {
    let composer: Composer
    let writeCards: () -> Void

    @Environment(AppModel.self) private var model
    @State private var isPicking = false
    @State private var isBrowsing = false
    @State private var camera = CameraCapture()

    var body: some View {
        let isRecording = model.voice.isRecording(in: composer)
        MenuButton(
            name: String(localized: "Photos and videos"),
            hint: String(localized: "Hold for more places to pick from."), identifier: "attach",
            past: .top, menu: places, tap: pickPhotos
        ) {
            Image("image")
                .foregroundStyle(isRecording ? Color.papoMuted : .primary)
                .frame(width: 48, height: 48)
                .overlay(alignment: .bottomTrailing) { HoldMark().padding(9) }
                .glassEffect(.regular, in: .circle)
        }
        .disabled(isRecording)
        .sheet(isPresented: $isPicking) {
            PhotoPanel(composer: composer)
        }
        .fileBrowser(isPresented: $isBrowsing, for: composer)
        .camera($camera.isOpen, answering: camera)
    }

    private func places() -> UIMenu {
        let file = UIAction(
            title: String(localized: "File"), image: UIImage(named: "file")
        ) { _ in isBrowsing = composer.beginAttaching() }
        let photo = UIAction(
            title: String(localized: "Camera"), image: UIImage(named: "camera")
        ) { _ in takePhoto() }
        let photos = UIAction(
            title: String(localized: "Photos and videos"), image: UIImage(named: "image")
        ) { _ in pickPhotos() }
        let cards = UIAction(
            title: String(localized: "Embed"), image: UIImage(named: "stack")
        ) { _ in writeCards() }
        let hasCamera = CameraCapture.isAvailable
        return UIMenu(children: hasCamera ? [file, photo, photos, cards] : [file, photos, cards])
    }

    private func pickPhotos() { isPicking = composer.beginAttaching() }

    private func takePhoto() {
        guard composer.beginAttaching() else { return }
        Task {
            await camera.open(outcomes: model.outcomes) { photo in
                composer.attach(name: PickedFile.photoName) { try PickedFile(taken: photo) }
            }
        }
    }
}

/// The small corner that says that there is more to a button when it is held.
private struct HoldMark: View {
    var body: some View {
        Path { path in
            path.addLines([CGPoint(x: 6, y: 0), CGPoint(x: 6, y: 6), CGPoint(x: 0, y: 6)])
            path.closeSubpath()
        }
        .fill(Color.papoMuted)
        .frame(width: 6, height: 6)
    }
}

extension View {
    /// Puts the button to the left of a field, at its last line. An edit changes no files.
    func attachButton(
        for composer: Composer, writeCards: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if composer.edit == nil { AttachButton(composer: composer, writeCards: writeCards) }
            self
        }
        .menusOpenPastThis()
    }
}
