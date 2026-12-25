//! Apple's file browser, and what is chosen there on its way into the message being written.

import PapoModel
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Attaches the files that are chosen, in their order.
    func fileBrowser(isPresented: Binding<Bool>, for composer: Composer) -> some View {
        // Folders are left out: nobody could open one in a message.
        fileImporter(
            isPresented: isPresented, allowedContentTypes: [.data], allowsMultipleSelection: true
        ) { chosen in
            for file in (try? chosen.get()) ?? [] {
                // One that is only in iCloud can take minutes to arrive.
                composer.attach(name: file.lastPathComponent) { try await PickedFile(lentAt: file) }
            }
        }
    }
}

extension PickedFile {
    /// Copies a file that is not Papo's: the browser lets the app at it, and whoever keeps it may have
    /// to fetch it first.
    fileprivate nonisolated init(lentAt place: URL) async throws {
        let isLocked = place.startAccessingSecurityScopedResource()
        defer {
            if isLocked { place.stopAccessingSecurityScopedResource() }
        }
        let reading = NSFileAccessIntent.readingIntent(with: place)
        self = try await withCheckedThrowingContinuation { continuation in
            NSFileCoordinator().coordinate(with: [reading], queue: OperationQueue()) { problem in
                continuation.resume(
                    with: Result {
                        if let problem { throw problem }
                        return try PickedFile(copying: reading.url)
                    })
            }
        }
    }
}
