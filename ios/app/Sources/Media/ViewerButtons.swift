//! What can be done with the picture in the viewer, and the way out of it.

import PapoFFI
import PapoModel
import SwiftUI

struct ViewerButtons: View {
    let picture: MessageMedia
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
                sharing.open(picture, of: account, problems: model.outcomes) { file in
                    ShareSheet.show([file])
                }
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
        .onChange(of: picture.original) { sharing.cancel() }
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
