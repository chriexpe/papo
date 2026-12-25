//! What can be done with the picture in the viewer, and the way out of it.

import PapoFFI
import PapoModel
import SwiftUI

struct ViewerButtons: View {
    let picture: FfiAttachment
    /// Nothing is done with a picture that the person has not seen.
    let isCovered: Bool
    let account: OpenAccount
    let close: () -> Void

    @Environment(AppModel.self) private var model
    @State private var sharing = FileOpening()
    @State private var saving = PictureSaving()

    var body: some View {
        HStack(spacing: 0) {
            FileButton(label: "Share", isBusy: sharing.isLoading) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 19))
            } action: {
                sharing.open(picture, of: account, problems: model.outcomes, in: ShareSheet.show)
            }
            .disabled(isCovered)
            .accessibilityIdentifier("viewer-share")
            FileButton(label: "Save to Photos", isBusy: saving.isSaving) {
                Image("download")
            } action: {
                saving.save([picture], of: account, outcomes: model.outcomes)
            }
            .disabled(isCovered)
            .accessibilityIdentifier("viewer-save")
            IconButton("x", "Close", action: close)
                .accessibilityIdentifier("viewer-close")
        }
        .padding(.horizontal, 5)
        .frame(minHeight: 54)
        .glassEffect(.regular, in: .capsule)
        // Its sheet would come up over a picture that nobody shared.
        .onChange(of: picture.id) { sharing.cancel() }
        .onDisappear { sharing.cancel() }
    }
}

/// Turns while the file is on its way, and does nothing more until then.
private struct FileButton<Icon: View>: View {
    let label: LocalizedStringKey
    let isBusy: Bool
    @ViewBuilder let icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            icon
                .opacity(isBusy ? 0 : 1)
                .overlay {
                    if isBusy { ProgressView() }
                }
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(label)
    }
}

/// Apple's own sheet, which also copies the file or puts it into Files. `ShareLink` cannot be used:
/// it wants the file before the tap, and never says when it can be deleted.
///
/// The file goes with the sheet. What the sheet itself says of its end comes too early, when
/// something was tried in it and given up, or not at all, when the viewer closes under it.
private final class ShareSheet: UIActivityViewController {
    private let file: AttachmentFile

    static func show(_ file: AttachmentFile) {
        guard let page = UIViewController.onTop else { return file.remove() }
        page.present(ShareSheet(file), animated: true)
    }

    private init(_ file: AttachmentFile) {
        self.file = file
        super.init(activityItems: [file.url], applicationActivities: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    deinit { file.remove() }
}
