//! The drawing of a voice message while it is recorded: a bar for each time that the SDK measured how
//! loud it was, the newest at the right.

public import Foundation

#if canImport(CoreGraphics)
    public import CoreGraphics
#endif

public struct RecordingBars: Equatable, Sendable {
    /// One for each bar that fits, from the left, within the room. A flat line where nothing was
    /// measured yet.
    public let frames: [CGRect]

    /// What is quieter than this is drawn as silence.
    private static let quietestDbov: CGFloat = -60

    /// `levels` are in dBov, the oldest first.
    public init(_ levels: [Int8], in room: CGSize) {
        let (width, step) = (WaveformBars.width, WaveformBars.width + WaveformBars.gap)
        let count = Int(max((room.width - width) / step + 1, 0).rounded(.down))
        let shown = levels.suffix(count)
        let silent = count - shown.count
        frames = (0..<count).map { index in
            let level = index < silent ? 0 : Self.share(shown[shown.startIndex + index - silent])
            let height = max(level * room.height, width)
            return CGRect(
                x: room.width - width - CGFloat(count - 1 - index) * step,
                y: (room.height - height) / 2, width: width, height: height)
        }
    }

    /// How much of the height a level fills, from 0 to 1.
    private static func share(_ dbov: Int8) -> CGFloat {
        min(max(1 - CGFloat(dbov) / quietestDbov, 0), 1)
    }
}
