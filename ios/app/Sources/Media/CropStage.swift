//! A picture behind the frame that cuts it: what is outside is dimmed, and the fingers move the picture
//! and not the frame, but for the corners of a free one. Where either may go is `PictureCrop`'s.

import PapoModel
import SwiftUI

struct CropStage: View {
    let image: UIImage
    /// Of a frame of this width, as what the picture becomes has them.
    var cornerRadius: (CGFloat) -> CGFloat = { _ in 0 }
    @Binding var crop: PictureCrop

    /// How far a finger went. Nil while none is down, also when iOS takes the touch away.
    @GestureState private var dragged: CGSize? = nil
    @GestureState private var pinched: Pinch? = nil
    /// Tells also when iOS takes the touch away, which ends the pull like the finger does.
    @GestureState private var isPulling = false
    @State private var pull: Pull?

    /// Between the frame and the edges of the stage.
    private static let rim: CGFloat = 28

    private struct Pinch: Equatable {
        /// Since the fingers came down.
        let factor: Double
        /// Between them, when they came down.
        let place: CGPoint
    }

    private struct Pull {
        let corner: CropCorner
        let way: CGSize
    }

    var body: some View {
        GeometryReader { stage in
            // The picture stays with this one while a corner is pulled.
            let resting = frame(in: stage.size)
            let frame = pulled(resting)
            ZStack {
                PlacedPicture(image: image, crop: crop, frameWidth: resting.width)
                    // It reaches over the stage. What lies over it would be laid out in its size.
                    .frame(width: stage.size.width, height: stage.size.height)
                shade(stage.size, around: frame)
                RoundedRectangle(cornerRadius: cornerRadius(frame.width), style: .continuous)
                    .strokeBorder(.white, lineWidth: 2)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                if dragged != nil || pinched != nil || pull != nil {
                    Thirds()
                        .stroke(.white.opacity(0.4), lineWidth: 1)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
            .frame(width: stage.size.width, height: stage.size.height)
            .clipped()
            .contentShape(.rect)
            .gesture(drag.simultaneously(with: pinch))
            .overlay {
                if crop.form == .free { corners(of: frame, restingWidth: resting.width) }
            }
            .onChange(of: dragged) { before, now in
                // A finger that stays down after a pinch goes on from where it is.
                guard let now, pinched == nil else { return }
                let before = before ?? .zero
                let way = CGSize(
                    width: now.width - before.width, height: now.height - before.height)
                crop.move(by: way, inFrameOfWidth: resting.width)
            }
            .onChange(of: pinched) { before, now in
                guard let now else { return }
                let place = CGPoint(x: now.place.x - resting.midX, y: now.place.y - resting.midY)
                crop.zoom(
                    to: crop.zoom * now.factor / (before?.factor ?? 1), around: place,
                    inFrameOfWidth: resting.width)
            }
            .onChange(of: isPulling) {
                guard !isPulling, let pull else { return }
                withAnimation(.snappy) {
                    crop.pull(pull.corner, by: pull.way, inFrameOfWidth: resting.width)
                    self.pull = nil
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Crop area")
            .accessibilityValue(Text(verbatim: crop.zoomInWords))
            .accessibilityHint("The actions move the picture.")
            .accessibilityActions {
                moves(resting.size)
                if crop.form == .free { sizes(resting.size) }
            }
            .accessibilityIdentifier("crop-area")
        }
    }

    // MARK: - Drawing

    /// In the middle of the stage, as large as there is room for.
    private func frame(in stage: CGSize) -> CGRect {
        let room = CGSize(
            width: max(stage.width - 2 * Self.rim, 1), height: max(stage.height - 2 * Self.rim, 1))
        let width = min(room.width, room.height * crop.shape)
        let height = width / crop.shape
        return CGRect(
            x: (stage.width - width) / 2, y: (stage.height - height) / 2, width: width,
            height: height)
    }

    /// Where a frame that rests here is while one of its corners is pulled.
    private func pulled(_ resting: CGRect) -> CGRect {
        guard let pull else { return resting }
        return crop.pulled(pull.corner, by: pull.way, inFrameOfWidth: resting.width)
            .offsetBy(dx: resting.minX, dy: resting.minY)
    }

    private func shade(_ stage: CGSize, around frame: CGRect) -> some View {
        Path { path in
            path.addRect(CGRect(origin: .zero, size: stage))
            path.addRoundedRect(
                in: frame,
                cornerSize: CGSize(
                    width: cornerRadius(frame.width), height: cornerRadius(frame.width)),
                style: .continuous)
        }
        .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
    }

    private func corners(of frame: CGRect, restingWidth: CGFloat) -> some View {
        ForEach(CropCorner.allCases, id: \.self) { corner in
            CornerMark(corner: corner)
                .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 20, height: 20)
                .frame(width: 48, height: 48)
                .contentShape(.rect)
                .gesture(pulling(corner))
                .position(
                    x: corner.isLeft ? frame.minX + 9 : frame.maxX - 9,
                    y: corner.isUpper ? frame.minY + 9 : frame.maxY - 9)
        }
        .accessibilityHidden(true)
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

    private func pulling(_ corner: CropCorner) -> some Gesture {
        // The corner goes along with the finger, so that its own space would move under it.
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { pull = Pull(corner: corner, way: $0.translation) }
            .updating($isPulling) { _, isPulling, _ in isPulling = true }
    }

    /// For VoiceOver, in steps of a tenth of the frame.
    @ViewBuilder private func moves(_ frame: CGSize) -> some View {
        Button("Move up") { move(right: 0, down: -0.1, frame) }
        Button("Move down") { move(right: 0, down: 0.1, frame) }
        Button("Move left") { move(right: -0.1, down: 0, frame) }
        Button("Move right") { move(right: 0.1, down: 0, frame) }
    }

    /// The same for the size of a free frame, whose lower right corner moves.
    @ViewBuilder private func sizes(_ frame: CGSize) -> some View {
        Button("Narrower") { pull(right: -0.1, down: 0, frame) }
        Button("Wider") { pull(right: 0.1, down: 0, frame) }
        Button("Shorter") { pull(right: 0, down: -0.1, frame) }
        Button("Taller") { pull(right: 0, down: 0.1, frame) }
    }

    private func pull(right: Double, down: Double, _ frame: CGSize) {
        crop.pull(
            .lowerRight, by: CGSize(width: right * frame.width, height: down * frame.height),
            inFrameOfWidth: frame.width)
    }

    private func move(right: Double, down: Double, _ frame: CGSize) {
        crop.move(
            by: CGSize(width: right * frame.width, height: down * frame.height),
            inFrameOfWidth: frame.width)
    }
}

/// The two sides of a frame that meet in one of its corners.
private struct CornerMark: Shape {
    let corner: CropCorner

    nonisolated func path(in frame: CGRect) -> Path {
        let x = corner.isLeft ? frame.minX : frame.maxX
        let y = corner.isUpper ? frame.minY : frame.maxY
        return Path { path in
            path.move(to: CGPoint(x: corner.isLeft ? frame.maxX : frame.minX, y: y))
            path.addLine(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x, y: corner.isUpper ? frame.maxY : frame.minY))
        }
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
