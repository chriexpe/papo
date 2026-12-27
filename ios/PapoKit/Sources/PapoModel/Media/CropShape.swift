//! What shapes the frame that cuts a picture can have, and which part of a picture was cut out before,
//! as a crop that can be changed again. The crop itself is `PictureCrop`.

import Foundation
public import PapoFFI

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

public enum CropShape: Hashable, Sendable {
    /// The picture's own.
    case original
    /// Whatever its corners were pulled to. Until then, the shape that it had before.
    case free
    /// This width for each of its height.
    case fixed(Double)

    public static let square = Self.fixed(1)
    public static let wide = Self.fixed(16 / 9)

    func shape(of picture: CGSize) -> Double {
        switch self {
        case .original, .free: picture.width / picture.height
        case .fixed(let shape): shape
        }
    }

    /// Whether whole pixels in this shape can be `part`.
    fileprivate func fits(_ part: FfiCropRect, of picture: CGSize) -> Bool {
        let shape = shape(of: picture)
        let (width, height) = (Double(part.width), Double(part.height))
        return abs(width - height * shape) <= 1 || abs(height - width / shape) <= 1
    }
}

public enum CropCorner: CaseIterable, Sendable {
    case upperLeft, upperRight, lowerLeft, lowerRight

    public var isLeft: Bool { self == .upperLeft || self == .lowerLeft }
    public var isUpper: Bool { self == .upperLeft || self == .upperRight }
}

/// What is done to a picture before it is sent: turned first, then cut.
public struct PictureCut: Equatable, Sendable {
    /// Clockwise, from 0 to 3.
    public let quarterTurns: UInt8
    /// In pixels of the turned picture. Nil for all of it.
    public let area: FfiCropRect?

    /// Nil when nothing is done to it.
    init?(quarterTurns: UInt8, area: FfiCropRect?) {
        guard quarterTurns % 4 != 0 || area != nil else { return nil }
        self.quarterTurns = quarterTurns % 4
        self.area = area
    }
}

extension PictureCrop {
    /// Beyond this, a picture in a message shows nothing but its pixels.
    static let mostZoomOfAttachment = 6.0

    /// The whole of a picture of this size in pixels, or what was cut out of it before.
    public init(width: Int, height: Int, cut: PictureCut?) {
        self.init(
            width: width, height: height, form: .original, mostZoom: Self.mostZoomOfAttachment)
        guard let cut else { return }
        for _ in 0..<cut.quarterTurns { turn() }
        guard let area = cut.area, isInside(area) else { return }
        form = [.original, .square, .wide].first { $0.fits(area, of: turned) } ?? .free
        show(
            CGRect(
                x: Double(area.x), y: Double(area.y), width: Double(area.width),
                height: Double(area.height)))
    }

    /// Nil when the picture goes as it is.
    public var cut: PictureCut? {
        let all = FfiCropRect(
            x: 0, y: 0, width: UInt32(turned.width), height: UInt32(turned.height))
        return PictureCut(quarterTurns: quarterTurns, area: area == all ? nil : area)
    }

    private func isInside(_ area: FfiCropRect) -> Bool {
        area.width > 0 && area.height > 0
            && Double(area.x) + Double(area.width) <= turned.width
            && Double(area.y) + Double(area.height) <= turned.height
    }
}
