//! Puts a picture among the person's photos, for which iOS asks them once.

import PapoFFI
import PapoModel
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// One picture at a time.
@Observable
final class PictureSaving {
    private(set) var isSaving = false

    /// Goes on when whoever asked for it goes away. What became of it goes to `outcomes`, since it
    /// cannot be seen here.
    func save(_ picture: FfiAttachment, of account: OpenAccount, outcomes: Outcomes) {
        guard let id = picture.id, !isSaving else { return }
        isSaving = true
        Task {
            await save(picture, id: id, of: account, outcomes: outcomes)
            isSaving = false
        }
    }

    private func save(
        _ picture: FfiAttachment, id: String, of account: OpenAccount, outcomes: Outcomes
    ) async {
        // Before anything is downloaded for nothing. Papo only ever adds to the photos.
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
            outcomes.reportRefusal(String(localized: "Papo can’t add to your photos."))
            return
        }
        do {
            let file = try await account.session.attachmentFile(
                id: id, name: picture.originalFileName ?? "", in: .temporaryDirectory)
            defer { file.remove() }
            let type = picture.mimeType.flatMap { UTType(mimeType: $0, conformingTo: .image) }
            try await Self.add(file.url, as: type)
            outcomes.confirm(String(localized: "Saved to Photos"))
        } catch {
            outcomes.report(String(localized: "Couldn’t save this image. Try again.")) {
                self.save(picture, of: account, outcomes: outcomes)
            }
        }
    }

    /// The file itself, so that nothing of the picture is lost. Without a `type`, Photos goes by the
    /// file's name.
    private nonisolated static func add(_ file: URL, as type: UTType?) async throws {
        // Belongs to no actor, because Photos calls the block on a queue of its own.
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.contentType = type
            PHAssetCreationRequest.forAsset()
                .addResource(with: .photo, fileURL: file, options: options)
        }
    }
}
