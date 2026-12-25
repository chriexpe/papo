//! The room a received picture takes in a row, known before anything of it is loaded, so that a
//! row never changes height when a picture arrives; and which of its files are worth loading.

public import Foundation
public import PapoFFI

#if canImport(CoreGraphics)
    // Sizes can be compared only with this. On Linux, Foundation has it.
    import CoreGraphics
#endif

/// At most 480 × 360 points and as wide as its column. Small pictures fill that room too.
public struct PictureBox: Equatable, Sendable {
    public let size: CGSize
    /// How the picture sits in it: some shapes would leave no room to say that it failed.
    public let fit: FfiMediaFit

    private static let largest = CGSize(width: 480, height: 360)
    private static let smallest = CGSize(width: 132, height: 56)

    /// A room that something else than the picture decides.
    public init(size: CGSize, fit: FfiMediaFit) {
        self.size = size
        self.fit = fit
    }

    /// `columnWidth` in points; one without an end gives the largest box.
    public init(_ size: FfiMediaSize, columnWidth: CGFloat) {
        let bounds = Self.bounds(columnWidth: columnWidth)
        let room = CGSize(width: Double(bounds.maxWidthPt), height: Double(bounds.maxHeightPt))
        // Refused only for bounds and sides that are not positive, and these are.
        let box = try? mediaBox(size: size.filling, bounds: bounds)
        let fitted =
            box.map { CGSize(width: Double($0.widthPt), height: Double($0.heightPt)) } ?? room
        self.size = CGSize(
            width: min(max(fitted.width, Self.smallest.width), room.width),
            height: max(fitted.height, Self.smallest.height))
        let isTooSmall =
            fitted.width < Self.smallest.width || fitted.height < Self.smallest.height
        fit = size == .unknown || isTooSmall ? .letterbox : .fill
    }

    /// The most that pictures get in a column of this width, one of them or several.
    static func bounds(columnWidth: CGFloat) -> FfiMediaBounds {
        let width = columnWidth.isFinite ? min(largest.width, max(columnWidth, 1)) : largest.width
        return FfiMediaBounds(maxWidthPt: Float(width), maxHeightPt: Float(largest.height))
    }

    /// The longer side in pixels that a picture of this size needs to look sharp in the box. That is
    /// more than the box has where the box cuts off some of the picture.
    public func longerSide(of picture: FfiMediaSize, scale: CGFloat) -> Int {
        let sharpness = try? pictureSharpness(
            size: picture, boxWidthPt: Float(size.width), boxHeightPt: Float(size.height), fit: fit,
            scale: Float(scale), decodedWidthPx: 0, decodedHeightPx: 0)
        let own = max(size.width, size.height) * scale
        return Int((sharpness.map { Double($0.neededLongPx) } ?? own).rounded(.up))
    }
}

extension FfiMediaSize {
    /// The SDK never enlarges a picture whose own size it knows, only a shape.
    fileprivate var filling: FfiMediaSize {
        switch self {
        case .exact(let width, let height), .shape(let width, let height):
            width > 0 && height > 0 ? .shape(widthPx: width, heightPx: height) : Self.usual
        case .unknown: Self.usual
        }
    }

    private static let usual = FfiMediaSize.shape(widthPx: 4, heightPx: 3)
}

extension FfiAttachment {
    /// How a row shows it.
    public enum Showing: Equatable, Sendable {
        case picture
        case video
        /// A file too, until this device says that it plays it.
        case sound
        case file
        /// The server gives it to nobody.
        case blocked
    }

    public var showing: Showing {
        if moderation == .blocked || id == nil { return .blocked }
        return switch kind {
        case .image, .gif: .picture
        case .video: .video
        case .audio: .sound
        case .file: .file
        }
    }

    /// What to load to draw it in `box`: the server's small copy, which is there first, and the
    /// original after it where that copy would look blurred.
    public func pictures(in box: PictureBox, scale: CGFloat) -> [FfiMediaSource] {
        guard let id else { return [] }
        let original = FfiMediaSource.attachment(id: id)
        guard thumbnailId != nil else { return [original] }
        let small = FfiMediaSource.thumbnail(id: id)
        let sharpness = try? pictureSharpness(
            size: mediaSize, boxWidthPt: Float(box.size.width),
            boxHeightPt: Float(box.size.height), fit: box.fit, scale: Float(scale),
            decodedWidthPx: UInt32(clamping: thumbnailWidth ?? 0),
            decodedHeightPx: UInt32(clamping: thumbnailHeight ?? 0))
        return sharpness?.sharpEnough == true ? [small] : [small, original]
    }
}
