//! Choosing a picture of a person or a server: Apple's photo picker, file browser or camera, and after that the
//! page on which it is cut.

import PapoModel
import PhotosUI
import SwiftUI

/// Which of these pages is open.
@Observable
final class PicturePicking {
    fileprivate var showsPhotos = false
    fileprivate var showsFiles = false
    fileprivate var photo: PhotosPickerItem?
    fileprivate var editing: PictureEditing?
    fileprivate let camera = CameraCapture()
    /// What the open one is for.
    @ObservationIgnored private var use: PictureUse?

    /// It runs outside the app, so iOS asks for no permission.
    func openPhotos(for use: PictureUse) {
        self.use = use
        // The same one again is a choice, too.
        photo = nil
        showsPhotos = true
    }

    func openFiles(for use: PictureUse) {
        self.use = use
        showsFiles = true
    }

    func openCamera(for use: PictureUse, outcomes: Outcomes) {
        self.use = use
        Task { [weak self, camera] in
            await camera.open(outcomes: outcomes) { [weak self] photo in
                self?.edit { try PickedFile(taken: photo) }
            }
        }
    }

    fileprivate func edit(_ load: @escaping @Sendable () async throws -> PickedFile) {
        guard let use else { return }
        let next = PictureEditing(for: use, load: load)
        Task {
            // UIKit presents nothing while the page that it was chosen on goes away.
            while UIViewController.coversPages { try? await Task.sleep(for: .milliseconds(50)) }
            editing = next
        }
    }
}

extension View {
    /// Shows the pages that `picking` opens.
    func picksPictures(with picking: PicturePicking, for account: OpenAccount) -> some View {
        modifier(PicturePages(picking: picking, account: account))
    }
}

private struct PicturePages: ViewModifier {
    let picking: PicturePicking
    let account: OpenAccount

    func body(content: Content) -> some View {
        @Bindable var picking = picking
        @Bindable var camera = picking.camera
        content
            .photosPicker(
                isPresented: $picking.showsPhotos, selection: $picking.photo, matching: .images,
                // The SDK does not cut the iPhone's own format.
                preferredItemEncoding: .compatible
            )
            .onChange(of: picking.photo) { _, photo in
                if let photo { picking.edit { try await photo.file() } }
            }
            .fileImporter(
                isPresented: $picking.showsFiles, allowedContentTypes: [.image],
                allowsMultipleSelection: false
            ) { chosen in
                guard let file = try? chosen.get().first else { return }
                picking.edit { try await PickedFile(lentAt: file) }
            }
            .camera($camera.isOpen, answering: camera)
            .fullScreenCover(item: $picking.editing) { editing in
                PictureEditor(editing: editing, account: account)
            }
    }
}
