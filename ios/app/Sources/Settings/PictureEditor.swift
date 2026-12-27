//! Apple's full page over the app in which a picture is moved, enlarged and turned behind
//! its frame. It closes with Save; the row it came from says what becomes of it.

import PapoModel
import SwiftUI

struct PictureEditor: View {
    let editing: PictureEditing
    let account: OpenAccount

    var body: some View {
        EditorPage(title: editing.use.name, save: save) { content }
            .task { await editing.open(in: account.session) }
    }

    /// Nil until there is something to save.
    private var save: (() -> Void)? {
        editing.opened.map { opened in { editing.use.save(opened) } }
    }

    @ViewBuilder private var content: some View {
        @Bindable var editing = editing
        if let whole = editing.opened, whole.staysWhole {
            WholePicture(image: whole.image)
        } else if let opened = Binding($editing.opened) {
            VStack(spacing: 0) {
                CropStage(
                    image: opened.wrappedValue.image, cornerRadius: editing.use.cornerRadius,
                    crop: opened.crop)
                VStack(spacing: 8) {
                    CropControls(crop: opened.crop)
                    Text("Drag to position. Pinch or use the slider to zoom.")
                        .font(.footnote)
                        .foregroundStyle(Color.papoMuted)
                        .multilineTextAlignment(.center)
                        // The picture needs the room more.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
        } else if let problem = editing.problem {
            FeedbackLineView(line: problem) {
                Task { await editing.open(in: account.session) }
            }
            .padding(24)
        } else {
            ProgressView()
                .controlSize(.large)
                .accessibilityLabel("Opening the picture…")
        }
    }
}

/// A picture that is not cut. Nobody needs to see it move here: they just chose it.
private struct WholePicture: View {
    let image: UIImage

    var body: some View {
        VStack(spacing: 24) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 240, maxHeight: 240)
                .accessibilityHidden(true)
            Text("An animated GIF isn’t cropped and keeps moving.")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}
