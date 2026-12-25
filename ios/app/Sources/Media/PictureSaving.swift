//! Puts pictures and videos among the person's photos, for which iOS asks them once.

import PapoFFI
import PapoModel
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// One request at a time.
@Observable
final class PictureSaving {
    private(set) var isSaving = false

    /// Goes on when whoever asked for it goes away. What became of it goes to `outcomes`, since it
    /// cannot be seen here.
    func save(_ media: [FfiAttachment], of account: OpenAccount, outcomes: Outcomes) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            await add(media, of: account, outcomes: outcomes)
            isSaving = false
        }
    }

    private func add(
        _ media: [FfiAttachment], of account: OpenAccount, outcomes: Outcomes
    ) async {
        // Before anything is downloaded for nothing. Papo only ever adds to the photos.
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
            outcomes.reportRefusal(String(localized: "Papo can’t add to your photos."))
            return
        }
        for (index, item) in media.enumerated() {
            guard let id = item.id else { continue }
            do {
                let file = try await account.session.attachmentFile(
                    id: id, name: item.originalFileName ?? "", in: .temporaryDirectory)
                defer { file.remove() }
                try await Self.add(file.url, isVideo: item.kind == .video, mimeType: item.mimeType)
            } catch {
                outcomes.report(item.savingProblem) {
                    // Those before it are among the photos already.
                    self.save(Array(media[index...]), of: account, outcomes: outcomes)
                }
                return
            }
        }
        outcomes.confirm(String(localized: "Saved to Photos"))
    }

    /// The file itself, so that nothing of it is lost. Without a type that iOS knows, Photos goes by
    /// the file's name.
    private nonisolated static func add(
        _ file: URL, isVideo: Bool, mimeType: String?
    ) async throws {
        let type =
            mimeType
            .flatMap { UTType(mimeType: $0, conformingTo: isVideo ? .movie : .image) }
            .flatMap { $0.isDynamic ? nil : $0 }
        // Belongs to no actor, because Photos calls the block on a queue of its own.
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.contentType = type
            PHAssetCreationRequest.forAsset()
                .addResource(with: isVideo ? .video : .photo, fileURL: file, options: options)
        }
    }
}

extension FfiAttachment {
    fileprivate var savingProblem: String {
        kind == .video
            ? String(localized: "Couldn’t save this video. Try again.")
            : String(localized: "Couldn’t save this image. Try again.")
    }
}
