//! Photos and videos on their way from Apple's picker, into the message being written or elsewhere.

import CoreTransferable
import PapoModel
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension Composer {
    /// Attaches them in this order. One that is only in iCloud can take minutes to arrive.
    func attach(_ picked: [PhotosPickerItem]) {
        for item in picked {
            attach(name: item.provisionalName) { try await item.file() }
        }
    }
}

extension PhotosPickerItem {
    /// One that is only in iCloud can take minutes to arrive.
    func file() async throws -> PickedFile {
        guard let media = try await loadTransferable(type: PickedMedia.self) else {
            throw CocoaError(.fileReadUnknown)
        }
        return media.file
    }

    /// What the file is called until it arrives and tells its own name. The ending says what kind
    /// of file it is.
    fileprivate var provisionalName: String {
        let photo = supportedContentTypes.first { $0.conforms(to: .image) }
        let type = photo ?? supportedContentTypes.first { $0.conforms(to: .movie) }
        let name = photo == nil ? String(localized: "Video") : String(localized: "Photo")
        let ending = type?.preferredFilenameExtension ?? (photo == nil ? "mov" : "jpeg")
        return "\(name).\(ending)"
    }
}

private nonisolated struct PickedMedia: Transferable {
    let file: PickedFile

    static var transferRepresentation: some TransferRepresentation {
        // The first that fits is taken: of a Live Photo the picture, not its film.
        FileRepresentation(importedContentType: .image) { try PickedMedia(lent: $0) }
        FileRepresentation(importedContentType: .movie) { try PickedMedia(lent: $0) }
    }

    /// The file is there only until this returns.
    private init(lent: ReceivedTransferredFile) throws {
        file = try PickedFile(copying: lent.file)
    }
}
