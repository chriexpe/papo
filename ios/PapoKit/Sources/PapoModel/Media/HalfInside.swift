//! When enough of a picture is on the screen that it is worth moving.

public import Foundation

#if canImport(CoreGraphics)
    // On Linux, Foundation has it.
    public import CoreGraphics
#endif

extension CGRect {
    /// Whether at least half of it lies in `room`. Nothing does of what has no size.
    public func isHalfInside(_ room: CGRect) -> Bool {
        let shared = intersection(room)
        guard !isEmpty, !shared.isNull else { return false }
        return shared.width * shared.height * 2 >= width * height
    }
}
