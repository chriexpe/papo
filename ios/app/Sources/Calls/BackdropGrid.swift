//! The backgrounds of the camera's picture to choose from: none, the blur, the two that Papo brings and
//! the person's own, three in a row. In the settings, and for oneself in a call.

import PapoFFI
import PapoModel
import PhotosUI
import SwiftUI

struct BackdropGrid: View {
    let backdrops: CameraBackdrops

    @State private var picked: PhotosPickerItem?
    @State private var isAdding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
                ForEach(backdrops.all, id: \.self) { backdrop in
                    BackdropTile(backdrops: backdrops, backdrop: backdrop)
                }
                // Made here, as the picker asks for its label outside the main actor.
                let tile = AddingTile(isAdding: isAdding)
                PhotosPicker(selection: $picked, matching: .images) { tile }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .disabled(isAdding)
                    .accessibilityIdentifier("backdrop-add")
            }
            if let line { FeedbackLineView(line: line) }
            if backdrops.status == .loading {
                Text("Preparing the background…")
                    .font(.footnote)
                    .foregroundStyle(Color.papoMuted)
            }
        }
        .onChange(of: picked) { _, photo in
            guard let photo else { return }
            picked = nil
            Task { await add(photo) }
        }
    }

    private var line: FeedbackLine? {
        switch (backdrops.problem, backdrops.status) {
        case (.notSaved, _):
            FeedbackLine(text: "Could not save this choice. Try again.")
        case (.unreadable, _):
            FeedbackLine(text: "Choose a JPEG, PNG or WebP image up to 8 MB.")
        case (.full, _):
            FeedbackLine(text: "Eight images saved. Remove an unused image to add another.")
        case (nil, .failed):
            FeedbackLine(text: "Video paused. Choose a background to try again.")
        case (nil, .invalidImage):
            FeedbackLine(text: "Video paused. Choose a different image.")
        default: nil
        }
    }

    /// The iPhone's photos are larger than any picture of the camera, and often in Apple's own format.
    private func add(_ photo: PhotosPickerItem) async {
        isAdding = true
        defer { isAdding = false }
        guard let file = try? await photo.file(),
            let picture = await Pictures.decode(file.bytes, maxPixels: 1920),
            let bytes = picture.jpegData(compressionQuality: 0.9)
        else { return backdrops.couldNotRead() }
        await backdrops.add(bytes)
    }
}

private struct BackdropTile: View {
    let backdrops: CameraBackdrops
    let backdrop: CameraBackdrops.Backdrop

    var body: some View {
        let isChosen = backdrops.chosen == backdrop
        Button {
            Task { await backdrops.choose(backdrop) }
        } label: {
            ZStack {
                if let picture = backdrops.thumbnails[backdrop]?.picture {
                    Color.clear.overlay { picture.resizable().scaledToFill() }
                    if !isOwn {
                        CallChip(words: name, isSmall: true)
                            .padding(4)
                            .frame(
                                maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading
                            )
                    }
                } else {
                    Text(verbatim: name).font(.caption.weight(.medium))
                }
            }
            .backdropShape()
            .overlay {
                if isChosen {
                    BackdropShape.shape.strokeBorder(.tint, lineWidth: 2)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            if case .image(let id) = backdrop {
                Button(role: .destructive) {
                    Task { await backdrops.remove(id) }
                } label: {
                    Label("Remove", image: "trash")
                }
            }
        }
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("backdrop")
    }

    private func number(of image: String) -> Int {
        (backdrops.images.firstIndex(of: image) ?? 0) + 1
    }

    private var isOwn: Bool {
        if case .image = backdrop { true } else { false }
    }

    private var name: String {
        switch backdrop {
        case .off: String(localized: "Off")
        case .blur: String(localized: "Blur")
        case .hills: String(localized: "Hills")
        case .dusk: String(localized: "Dusk")
        case .image(let id):
            String(localized: "Image \(number(of: id))")
        }
    }
}

private struct AddingTile: View {
    let isAdding: Bool

    var body: some View {
        ZStack {
            if isAdding {
                ProgressView()
            } else {
                Text("Add image…").font(.caption.weight(.medium))
            }
        }
        .backdropShape()
    }
}

private struct BackdropShape: ViewModifier {
    static let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(16 / 9, contentMode: .fit)
            .background(Color.papoTile)
            .clipShape(Self.shape)
            .contentShape(Self.shape)
    }
}

extension View {
    fileprivate func backdropShape() -> some View { modifier(BackdropShape()) }
}

extension FfiCameraThumbnail {
    fileprivate var picture: Image? {
        let (width, height) = (Int(widthPx), Int(heightPx))
        guard let provider = CGDataProvider(data: rgba as CFData),
            let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true,
                intent: .defaultIntent)
        else { return nil }
        return Image(decorative: image, scale: 1)
    }
}
