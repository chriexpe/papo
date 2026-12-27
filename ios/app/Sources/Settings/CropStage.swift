//! A picture behind the frame that cuts it: what is outside is dimmed, and the fingers move the picture
//! and not the frame. Where it may go is `PictureCrop`'s.

import PapoModel
import SwiftUI

struct CropStage: View {
    let image: UIImage
    /// What it becomes, which gives the frame its corners.
    let use: PictureUse
    @Binding var crop: PictureCrop

    /// How far a finger went. Nil while none is down, also when iOS takes the touch away.
    @GestureState private var dragged: CGSize? = nil
    @GestureState private var pinched: Pinch? = nil

    /// Between the frame and the edges of the stage.
    private static let rim: CGFloat = 28

    private struct Pinch: Equatable {
        /// Since the fingers came down.
        let factor: Double
        /// Between them, when they came down.
        let place: CGPoint
    }

    var body: some View {
        GeometryReader { stage in
            let frame = frame(in: stage.size)
            ZStack {
                shownPicture(frame.width)
                shade(stage.size, around: frame)
                RoundedRectangle(cornerRadius: corners(frame), style: .continuous)
                    .strokeBorder(.white, lineWidth: 2)
                    .frame(width: frame.width, height: frame.height)
                if dragged != nil || pinched != nil {
                    Thirds()
                        .stroke(.white.opacity(0.4), lineWidth: 1)
                        .frame(width: frame.width, height: frame.height)
                }
            }
            .frame(width: stage.size.width, height: stage.size.height)
            .clipped()
            .contentShape(.rect)
            .gesture(drag.simultaneously(with: pinch))
            .onChange(of: dragged) { before, now in
                // A finger that stays down after a pinch goes on from where it is.
                guard let now, pinched == nil else { return }
                let before = before ?? .zero
                let way = CGSize(
                    width: now.width - before.width, height: now.height - before.height)
                crop.move(by: way, inFrameOfWidth: frame.width)
            }
            .onChange(of: pinched) { before, now in
                guard let now else { return }
                let place = CGPoint(x: now.place.x - frame.midX, y: now.place.y - frame.midY)
                crop.zoom(
                    to: crop.zoom * now.factor / (before?.factor ?? 1), around: place,
                    inFrameOfWidth: frame.width)
            }
            .accessibilityElement()
            .accessibilityLabel("Crop area")
            .accessibilityValue(Text(verbatim: crop.zoomInWords))
            .accessibilityHint("The actions move the picture.")
            .accessibilityActions { moves(frame.size) }
            .accessibilityIdentifier("crop-area")
        }
    }

    // MARK: - Drawing

    /// In the middle of the stage, as large as there is room for.
    private func frame(in stage: CGSize) -> CGRect {
        let room = CGSize(
            width: max(stage.width - 2 * Self.rim, 1), height: max(stage.height - 2 * Self.rim, 1))
        let width = min(room.width, room.height * use.shape)
        let height = width / use.shape
        return CGRect(
            x: (stage.width - width) / 2, y: (stage.height - height) / 2, width: width,
            height: height)
    }

    private func corners(_ frame: CGRect) -> CGFloat { use.cornerRadius(frame.width) }

    private func shownPicture(_ frameWidth: CGFloat) -> some View {
        PlacedPicture(image: image, crop: crop, frameWidth: frameWidth)
    }

    private func shade(_ stage: CGSize, around frame: CGRect) -> some View {
        Path { path in
            path.addRect(CGRect(origin: .zero, size: stage))
            path.addRoundedRect(
                in: frame, cornerSize: CGSize(width: corners(frame), height: corners(frame)),
                style: .continuous)
        }
        .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
        // Else it is as large as the picture, which reaches over the stage, and does not fit the frame.
        .frame(width: stage.width, height: stage.height)
    }

    // MARK: - Moving

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($dragged) { value, dragged, _ in dragged = value.translation }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .updating($pinched) { value, pinched, _ in
                pinched = Pinch(factor: value.magnification, place: value.startLocation)
            }
    }

    /// For VoiceOver, in steps of a tenth of the frame.
    @ViewBuilder private func moves(_ frame: CGSize) -> some View {
        Button("Move up") { move(right: 0, down: -0.1, frame) }
        Button("Move down") { move(right: 0, down: 0.1, frame) }
        Button("Move left") { move(right: -0.1, down: 0, frame) }
        Button("Move right") { move(right: 0.1, down: 0, frame) }
    }

    private func move(right: Double, down: Double, _ frame: CGSize) {
        crop.move(
            by: CGSize(width: right * frame.width, height: down * frame.height),
            inFrameOfWidth: frame.width)
    }
}

/// The whole picture, as large and as far from the middle of its frame as it was moved there.
struct PlacedPicture: View {
    let image: UIImage
    let crop: PictureCrop
    let frameWidth: CGFloat

    var body: some View {
        let place = crop.placement(inFrameOfWidth: frameWidth)
        Image(uiImage: image)
            .resizable()
            .frame(width: place.size.width, height: place.size.height)
            .rotationEffect(.degrees(90 * Double(crop.quarterTurns)))
            .offset(place.moved)
    }
}

/// Two lines each way, which help to place something in the frame while the picture moves.
private struct Thirds: Shape {
    nonisolated func path(in frame: CGRect) -> Path {
        Path { path in
            for third in [1.0 / 3, 2.0 / 3] {
                let x = frame.minX + frame.width * third
                let y = frame.minY + frame.height * third
                path.move(to: CGPoint(x: x, y: frame.minY))
                path.addLine(to: CGPoint(x: x, y: frame.maxY))
                path.move(to: CGPoint(x: frame.minX, y: y))
                path.addLine(to: CGPoint(x: frame.maxX, y: y))
            }
        }
    }
}
