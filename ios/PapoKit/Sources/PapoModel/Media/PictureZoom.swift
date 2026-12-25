//! How a picture lies in the viewer: whole at first, larger after a double tap or between two fingers.
//! And when a finger that pulls it down closes the viewer. Following the fingers is the app's.

public import Foundation

#if canImport(CoreGraphics)
    // Sizes can be compared only with this. On Linux, Foundation has it.
    import CoreGraphics
#endif

/// Everything in points. A zoom of 1 shows the whole picture.
public struct PictureZoom: Equatable, Sendable {
    public static let most: CGFloat = 5

    /// The whole picture as large as the room allows, also a small one.
    public let fitted: CGSize
    /// The zoom of a double tap: it leaves nothing of the room empty, and always shows a difference.
    public let closer: CGFloat

    private let room: CGSize

    /// `picture` may be in any unit: only its shape counts.
    public init(picture: CGSize, room: CGSize) {
        let picture = CGSize(width: max(picture.width, 1), height: max(picture.height, 1))
        let across = room.width / picture.width
        let down = room.height / picture.height
        let fit = min(across, down)
        fitted = CGSize(width: picture.width * fit, height: picture.height * fit)
        closer = fit > 0 ? min(max(max(across, down) / fit, 2), Self.most) : 1
        self.room = room
    }

    /// Whether `picture` is another version of the same one. The sides of a small copy are rounded, so
    /// its shape is a little off, which must not undo a zoom.
    public func holds(_ picture: CGSize, in room: CGSize) -> Bool {
        let other = PictureZoom(picture: picture, room: room)
        return room == self.room
            && abs(other.fitted.width - fitted.width) <= fitted.width * 0.02
            && abs(other.fitted.height - fitted.height) <= fitted.height * 0.02
    }

    /// The part of the fitted picture to show after a double tap at `point` of it. It can reach past an
    /// edge, where a scroll view stops by itself.
    public func area(around point: CGPoint) -> CGRect {
        let size = CGSize(width: room.width / closer, height: room.height / closer)
        return CGRect(
            x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width,
            height: size.height)
    }

    /// The longer side in pixels to decode a picture to once it is enlarged. Sixteen million pixels take
    /// 64 MB, and a photo from another camera can have ten times as many.
    public static func sharpestSide(of picture: CGSize) -> Int {
        let longer = max(picture.width, picture.height, 1)
        let shorter = max(min(picture.width, picture.height), 1)
        return Int((16_000_000 * longer / shorter).squareRoot())
    }
}

/// A finger that pulls the picture away from its place, in points.
public struct PictureDrag: Equatable, Sendable {
    public var moved: CGSize

    public init(moved: CGSize = .zero) { self.moved = moved }

    /// Whether a finger that starts at this speed, in points a second, means to close. Sideways it
    /// means the next picture, and in one that is enlarged another part of it.
    public static func begins(speed: CGPoint, zoom: CGFloat) -> Bool {
        zoom <= 1 && speed.y > abs(speed.x)
    }

    /// Whether to close when the finger lets go at this speed downwards. One that comes back up has
    /// changed its mind.
    public func closes(speed: CGFloat) -> Bool {
        moved.height > 0 && (speed > 600 || moved.height > 120 && speed > -50)
    }

    /// From 1 down to 0: how much of what lies behind the picture is still hidden.
    public var cover: Double {
        1 - Double(min(max(moved.height / 400, 0), 1))
    }
}
