//! Which part of a picture goes into a frame of a fixed shape: how it was moved, enlarged and turned
//! behind it. Nothing of the frame is ever empty. Following the fingers and drawing it is the app's,
//! cutting it out the SDK's.

public import Foundation
public import PapoFFI

#if canImport(CoreGraphics)
    // Sizes can be compared only with this. On Linux, Foundation has it.
    import CoreGraphics
#endif

public struct PictureCrop: Equatable, Sendable {
    /// At 1 the picture just covers the frame.
    public static let zooms: ClosedRange<Double> = 1...4

    /// Clockwise, from 0 to 3.
    public private(set) var quarterTurns: UInt8 = 0
    public private(set) var zoom = 1.0

    /// The width of the frame for each of its height.
    public let shape: Double

    /// In pixels, before any turn.
    private let picture: CGSize
    /// The point of the turned picture that is in the middle of the frame, in pixels.
    private var middle: CGPoint

    /// The middle of a picture of this size in pixels, as large as the frame lets it be.
    public init(width: Int, height: Int, shape: Double) {
        picture = CGSize(width: max(width, 1), height: max(height, 1))
        middle = CGPoint(x: picture.width / 2, y: picture.height / 2)
        self.shape = shape
    }

    private var turned: CGSize {
        quarterTurns.isMultiple(of: 2)
            ? picture : CGSize(width: picture.height, height: picture.width)
    }

    /// The part of the turned picture that the frame shows, in pixels.
    private var seen: CGSize {
        let width = min(turned.width, turned.height * shape) / zoom
        return CGSize(width: width, height: width / shape)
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
        self.zoom = min(max(zoom, Self.zooms.lowerBound), Self.zooms.upperBound)
        let after = seen.width / width
        middle.x += point.x * (before - after)
        middle.y += point.y * (before - after)
        keepInFrame()
    }

    /// Turns the picture clockwise by a quarter. What was in the middle of the frame stays there if
    /// the picture then still covers it.
    public mutating func turn() {
        middle = CGPoint(x: turned.height - middle.y, y: middle.x)
        quarterTurns = (quarterTurns + 1) % 4
        keepInFrame()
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
