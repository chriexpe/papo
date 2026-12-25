//! Choosing a picture for a profile: Apple's photo picker, file browser or camera, and after that the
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
    @ObservationIgnored fileprivate let camera = CameraCapture()
    /// What the open one is for.
    @ObservationIgnored private var picture = ProfilePicture.photo

    /// It runs outside the app, so iOS asks for no permission.
    func openPhotos(for picture: ProfilePicture) {
        self.picture = picture
        // The same one again is a choice, too.
        photo = nil
        showsPhotos = true
    }

    func openFiles(for picture: ProfilePicture) {
        self.picture = picture
        showsFiles = true
    }

    func openCamera(for picture: ProfilePicture, outcomes: Outcomes) {
        self.picture = picture
        Task {
            await camera.open(outcomes: outcomes) { [weak self] photo in
                self?.edit { try PickedFile(taken: photo) }
            }
        }
    }

    fileprivate func edit(_ load: @escaping @Sendable () async throws -> PickedFile) {
        let next = PictureEditing(picture, load: load)
        Task {
            // UIKit presents nothing while the page that it was chosen on goes away.
            while UIViewController.coversPages { try? await Task.sleep(for: .milliseconds(50)) }
            editing = next
        }
    }
}

extension View {
    /// Shows the pages that `picking` opens. `save` gets the picture as the person cut it.
    func picksPictures(
        with picking: PicturePicking, for account: OpenAccount,
        save: @escaping (ProfileChange) -> Void
    ) -> some View {
        modifier(PicturePages(picking: picking, account: account, save: save))
    }
}

private struct PicturePages: ViewModifier {
    let picking: PicturePicking
    let account: OpenAccount
    let save: (ProfileChange) -> Void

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
                PictureEditor(editing: editing, account: account, save: save)
            }
    }
}
