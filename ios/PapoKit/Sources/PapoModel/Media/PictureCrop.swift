//! Which part of a picture goes into a frame: how it was moved, enlarged and turned behind it. Nothing
//! of the frame is ever empty. Which shapes the frame can have, and an earlier cut as a crop again, are
//! `CropShape`'s. Following the fingers and drawing it is the app's, cutting it out the SDK's.

public import Foundation
public import PapoFFI

#if canImport(CoreGraphics)
    // Sizes can be compared only with this. On Linux, Foundation has it.
    import CoreGraphics
#endif

public struct PictureCrop: Equatable, Sendable {
    /// At 1 the picture just covers the frame.
    public let zooms: ClosedRange<Double>

    /// Clockwise, from 0 to 3.
    public internal(set) var quarterTurns: UInt8 = 0
    public private(set) var zoom = 1.0

    /// What the frame keeps to when the picture turns.
    public internal(set) var form: CropShape
    /// The width of the frame for each of its height.
    public private(set) var shape: Double

    /// In pixels, before any turn.
    private let picture: CGSize
    /// The point of the turned picture that is in the middle of the frame, in pixels.
    private var middle: CGPoint

    /// The middle of a picture of this size in pixels, as large as the frame lets it be.
    public init(width: Int, height: Int, form: CropShape, mostZoom: Double = 4) {
        picture = CGSize(width: max(width, 1), height: max(height, 1))
        middle = CGPoint(x: picture.width / 2, y: picture.height / 2)
        self.form = form
        shape = form.shape(of: picture)
        zooms = 1...mostZoom
    }

    /// The whole picture as it is turned, in pixels.
    var turned: CGSize {
        quarterTurns.isMultiple(of: 2)
            ? picture : CGSize(width: picture.height, height: picture.width)
    }

    /// The part of the turned picture that the frame shows, in pixels.
    private var seen: CGRect {
        let width = min(turned.width, turned.height * shape) / zoom
        let height = width / shape
        return CGRect(
            x: middle.x - width / 2, y: middle.y - height / 2, width: width, height: height)
    }

    /// Shows this part of the turned picture, which must not reach out of it.
    mutating func show(_ part: CGRect) {
        shape = part.width / part.height
        middle = CGPoint(x: part.midX, y: part.midY)
        zoom = 1
        zoom(to: seen.width / part.width)
    }

    // MARK: What a finger does

    /// Moves the picture by as much as a finger did, in points of a frame of this width.
    public mutating func move(by way: CGSize, inFrameOfWidth width: Double) {
        let pixels = seen.width / width
        middle.x -= way.width * pixels
        middle.y -= way.height * pixels
        keepInFrame()
    }

    /// Enlarges the picture and keeps what lies at `point` where it is, which is given from the middle
    /// of a frame of this width, in points.
    public mutating func zoom(
        to zoom: Double, around point: CGPoint = .zero, inFrameOfWidth width: Double = 1
    ) {
        let before = seen.width / width
        self.zoom = min(max(zoom, zooms.lowerBound), zooms.upperBound)
        let after = seen.width / width
        middle.x += point.x * (before - after)
        middle.y += point.y * (before - after)
        keepInFrame()
    }

    /// Turns the picture clockwise by a quarter, along with a frame that goes by the picture. What was
    /// in the middle of the frame stays there if the picture then still covers it.
    public mutating func turn() {
        middle = CGPoint(x: turned.height - middle.y, y: middle.x)
        quarterTurns = (quarterTurns + 1) % 4
        switch form {
        case .original, .free: shape = 1 / shape
        case .fixed: break
        }
        keepInFrame()
    }

    /// Gives the frame another form around the same middle.
    public mutating func take(_ form: CropShape) {
        self.form = form
        // A free frame begins as the one that was there.
        if form != .free { shape = form.shape(of: turned) }
        keepInFrame()
    }

    /// Where the frame is while a finger pulls one of its corners by `way`, in points from the upper
    /// left of a frame of this width. It stays on the picture and never gets too small to be held.
    public func pulled(
        _ corner: CropCorner, by way: CGSize, inFrameOfWidth width: Double
    ) -> CGRect {
        let points = width / seen.width
        let part = part(
            pulled: corner, by: CGSize(width: way.width / points, height: way.height / points))
        return CGRect(
            x: (part.minX - seen.minX) * points, y: (part.minY - seen.minY) * points,
            width: part.width * points, height: part.height * points)
    }

    /// Makes what the pulled frame holds all that the frame shows, as large as there is room for.
    public mutating func pull(
        _ corner: CropCorner, by way: CGSize, inFrameOfWidth width: Double
    ) {
        let pixels = seen.width / width
        show(
            part(pulled: corner, by: CGSize(width: way.width * pixels, height: way.height * pixels))
        )
    }

    /// `way` is in pixels.
    private func part(pulled corner: CropCorner, by way: CGSize) -> CGRect {
        let seen = seen
        // Then no part is so small that it would have to be enlarged beyond the most.
        let least = min(turned.width, turned.height) / zooms.upperBound
        let leastWidth = min(least, seen.width)
        let leastHeight = min(least, seen.height)
        var (left, right, top, bottom) = (seen.minX, seen.maxX, seen.minY, seen.maxY)
        if corner.isLeft {
            left = min(max(left + way.width, 0), right - leastWidth)
        } else {
            right = max(min(right + way.width, turned.width), left + leastWidth)
        }
        if corner.isUpper {
            top = min(max(top + way.height, 0), bottom - leastHeight)
        } else {
            bottom = max(min(bottom + way.height, turned.height), top + leastHeight)
        }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    private mutating func keepInFrame() {
        let half = CGSize(width: seen.width / 2, height: seen.height / 2)
        middle.x = min(max(middle.x, half.width), turned.width - half.width)
        middle.y = min(max(middle.y, half.height), turned.height - half.height)
    }

    // MARK: What becomes of it

    /// How to draw the picture behind a frame of this width: its size before the turns, and how far
    /// its middle is from the frame's. In points.
    public func placement(inFrameOfWidth width: Double) -> (size: CGSize, moved: CGSize) {
        let points = width / seen.width
        return (
            CGSize(width: picture.width * points, height: picture.height * points),
            CGSize(
                width: (turned.width / 2 - middle.x) * points,
                height: (turned.height / 2 - middle.y) * points)
        )
    }

    /// The same part for the SDK, in whole pixels of the turned picture, none of them outside of it.
    public var area: FfiCropRect {
        let width = max(seen.width.rounded(), 1)
        let height = max(seen.height.rounded(), 1)
        let x = min(max((middle.x - width / 2).rounded(), 0), turned.width - width)
        let y = min(max((middle.y - height / 2).rounded(), 0), turned.height - height)
        return FfiCropRect(
            x: UInt32(x), y: UInt32(y), width: UInt32(width), height: UInt32(height))
    }
}
