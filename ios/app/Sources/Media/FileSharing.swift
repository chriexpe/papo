//! Gets files of a message from the server and hands them to Apple's sheet together.

import PapoFFI
import PapoModel
import SwiftUI

final class FileSharing {
    private var loading: Task<Void, Never>?

    /// Takes the place of what was asked for before. `outcomes` hears of it at once: the menu that
    /// asked is closed, and the sheet can be long in coming.
    func share(_ attachments: [FfiAttachment], of account: OpenAccount, outcomes: Outcomes) {
        cancel()
        outcomes.confirm(String(localized: "Preparing…"))
        loading = Task {
            var files: [AttachmentFile] = []
            do {
                for attachment in attachments {
                    guard let id = attachment.id else { continue }
                    files.append(
                        try await account.session.attachmentFile(
                            id: id, name: attachment.originalFileName ?? "",
                            in: .temporaryDirectory))
                }
                try Task.checkCancellation()
                // UIKit refuses the sheet while something else comes in or goes away, such as the
                // video that the person looks at meanwhile.
                while UIViewController.onTop == nil {
                    try await Task.sleep(for: .milliseconds(100))
                }
                ShareSheet.show(files)
            } catch {
                for file in files { file.remove() }
                if Task.isCancelled { return }
                outcomes.report(String(localized: "Couldn’t get the file. Try again.")) {
                    self.share(attachments, of: account, outcomes: outcomes)
                }
            }
        }
    }

    /// The sheet would come up where nobody asked for it.
    func cancel() { loading?.cancel() }
}
