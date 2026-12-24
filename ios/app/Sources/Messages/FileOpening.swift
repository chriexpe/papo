//! Getting an attachment from the server and handing it to Apple's Quick Look.

import PapoFFI
import PapoModel
import QuickLook
import SwiftUI

/// One attachment's way there. A row that goes away calls it off, so that nothing opens over a
/// place where nobody asked for it.
@Observable
final class FileOpening {
    private var loading: Task<Void, Never>?

    var isLoading: Bool { loading != nil }

    /// Does nothing while the file is on its way. A problem goes to `problems`, because telling it
    /// in the row would change the row's height.
    func open(_ attachment: FfiAttachment, of account: OpenAccount, problems: Outcomes) {
        guard let id = attachment.id, loading == nil else { return }
        loading = Task {
            do {
                let file = try await account.session.attachmentFile(
                    id: id, name: attachment.originalFileName ?? "", in: .temporaryDirectory)
                // Called off while the finished file was on its way here.
                if Task.isCancelled { return file.remove() }
                FilePreview.show(file)
            } catch {
                if Task.isCancelled { return }
                problems.report(String(localized: "Couldn’t open this file. Try again.")) {
                    self.open(attachment, of: account, problems: problems)
                }
            }
            if !Task.isCancelled { loading = nil }
        }
    }

    func cancel() {
        loading?.cancel()
        loading = nil
    }
}

/// Apple's own viewer over everything else. No row presents it, because rows come and go. It
/// deletes the file when it closes.
private final class FilePreview: QLPreviewController, QLPreviewControllerDataSource,
    QLPreviewControllerDelegate
{
    private let file: AttachmentFile

    static func show(_ file: AttachmentFile) {
        let window = UIApplication.shared.connectedScenes
            .lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard var top = window?.rootViewController else { return file.remove() }
        while let above = top.presentedViewController { top = above }
        top.present(FilePreview(file), animated: true)
    }

    private init(_ file: AttachmentFile) {
        self.file = file
        super.init(nibName: nil, bundle: nil)
        dataSource = self
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(
        _ controller: QLPreviewController, previewItemAt index: Int
    ) -> any QLPreviewItem {
        file.url as NSURL
    }

    func previewControllerDidDismiss(_ controller: QLPreviewController) { file.remove() }
}
