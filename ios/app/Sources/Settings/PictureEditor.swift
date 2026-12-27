//! Apple's full page over the app in which a picture is moved, enlarged and turned behind
//! its frame. It closes with Save; the row it came from says what becomes of it.

import PapoModel
import SwiftUI

struct PictureEditor: View {
    let editing: PictureEditing
    let account: OpenAccount

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The same in both looks: it is about the picture.
                .background { Color.black.ignoresSafeArea() }
                .navigationTitle(Text(verbatim: editing.use.name))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        PanelCloseButton { dismiss() }
                    }
                    if let opened = editing.opened {
                        ToolbarItem(placement: .confirmationAction) { saveButton(opened) }
                    }
                }
        }
        .preferredColorScheme(.dark)
        .accessibilityAction(.escape) { dismiss() }
        .task { await editing.open(in: account.session) }
    }

    private func saveButton(_ opened: PictureEditing.Opened) -> some View {
        Button(role: .confirm) {
            editing.use.save(opened)
            dismiss()
        }
        .accessibilityLabel("Save")
        .accessibilityIdentifier("save-picture")
    }

    @ViewBuilder private var content: some View {
        @Bindable var editing = editing
        if let whole = editing.opened, whole.staysWhole {
            WholePicture(image: whole.image)
        } else if let opened = Binding($editing.opened) {
            VStack(spacing: 0) {
                CropStage(
                    image: opened.wrappedValue.image, use: editing.use, crop: opened.crop)
                CropControls(crop: opened.crop)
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

/// What a finger can do to the picture, too, and turning it.
private struct CropControls: View {
    @Binding var crop: PictureCrop

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                IconButton("rotate", "Rotate") { crop.turn() }
                    .accessibilityValue(Text(verbatim: "\(90 * Int(crop.quarterTurns))°"))
                    .accessibilityIdentifier("rotate-picture")
                Slider(value: zoom, in: PictureCrop.zooms) { Text("Zoom") }
                    .accessibilityValue(Text(verbatim: crop.zoomInWords))
                    .accessibilityIdentifier("zoom-picture")
            }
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

    private var zoom: Binding<Double> {
        Binding(get: { crop.zoom }, set: { crop.zoom(to: $0) })
    }
}

extension PictureCrop {
    var zoomInWords: String { zoom.formatted(.percent.precision(.fractionLength(0))) }
}
