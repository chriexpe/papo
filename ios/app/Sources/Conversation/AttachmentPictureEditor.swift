//! The page on which a picture of the message being written is cut and turned. The SDK does it when the
//! message is sent, so that what was cut away can be brought back until then.

import PapoFFI
import PapoModel
import SwiftUI

struct AttachmentPictureEditor: View {
    let file: DraftAttachment
    let composer: Composer
    @Binding var cut: PictureCut?

    @State private var crop: PictureCrop
    /// The whole picture for the screen, not in every detail.
    @State private var image: UIImage?
    @State private var isUnreadable = false

    private let whole: PictureCrop

    init(
        file: DraftAttachment, composer: Composer, picture: FfiImageInfo,
        cut: Binding<PictureCut?>
    ) {
        self.file = file
        self.composer = composer
        _cut = cut
        let (width, height) = (Int(picture.width), Int(picture.height))
        whole = PictureCrop(width: width, height: height, cut: nil)
        _crop = State(
            initialValue: PictureCrop(width: width, height: height, cut: cut.wrappedValue))
    }

    var body: some View {
        EditorPage(title: String(localized: "Edit image"), save: save) {
            if let image {
                VStack(spacing: 0) {
                    CropStage(image: image, crop: $crop)
                    controls
                }
            } else if isUnreadable {
                Text("Couldn’t open this picture.").foregroundStyle(Color.papoMuted)
            } else {
                ProgressView()
                    .controlSize(.large)
                    .accessibilityLabel("Opening the picture…")
            }
        }
        .task {
            let data = await composer.pictureData(of: file)
            image = await Pictures.decode(data, maxPixels: Pictures.mostPixels)
            isUnreadable = image == nil
        }
    }

    private var save: (() -> Void)? {
        image == nil ? nil : { cut = crop.cut }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            shapes
            CropControls(crop: $crop)
            HStack {
                Text(verbatim: size)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Color.papoMuted)
                    .accessibilityIdentifier("picture-size")
                Spacer()
                Button("Reset") {
                    withAnimation(.snappy) { crop = whole }
                }
                .disabled(crop == whole)
                .accessibilityIdentifier("reset-picture")
            }
        }
        // The picture needs the room more.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private var shapes: some View {
        Picker(selection: form) {
            Text("Original").tag(CropShape.original)
            Text("Free").tag(CropShape.free)
            Text("Square").tag(CropShape.square)
            Text(verbatim: "16:9").tag(CropShape.wide)
        } label: {
            Text("Shape")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("crop-shape")
    }

    private var form: Binding<CropShape> {
        Binding(
            get: { crop.form },
            set: { form in withAnimation(.snappy) { crop.take(form) } })
    }

    /// In pixels, also before the cut when there is one.
    private var size: String {
        let all = Self.words(whole.area)
        return crop.cut == nil ? all : "\(all) → \(Self.words(crop.area))"
    }

    private static func words(_ area: FfiCropRect) -> String { "\(area.width) × \(area.height)" }
}
