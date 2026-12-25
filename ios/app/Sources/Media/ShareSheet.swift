//! Apple's own sheet for sharing files, which also copies them or puts them into Files. `ShareLink`
//! cannot be used: it wants the file before the tap, and never says when it can be deleted.

import PapoModel
import SwiftUI

/// The files go with the sheet. What the sheet itself says of its end comes too early, when something
/// was tried in it and given up, or not at all, when the viewer closes under it.
final class ShareSheet: UIActivityViewController {
    private let files: [AttachmentFile]

    static func show(_ files: [AttachmentFile]) {
        let sheet = ShareSheet(files)
        // Without a page the files go at once.
        UIViewController.onTop?.present(sheet, animated: true)
    }

    private init(_ files: [AttachmentFile]) {
        self.files = files
        super.init(activityItems: files.map(\.url), applicationActivities: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    deinit {
        for file in files { file.remove() }
    }
}
