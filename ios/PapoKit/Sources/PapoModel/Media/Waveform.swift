//! The drawing of a sound: from its samples, which the app decodes, to the bars of a view. How loud
//! each bar is, the SDK works out.

public import Foundation
public import PapoFFI

#if canImport(CoreGraphics)
    public import CoreGraphics
#endif

/// Takes the samples of one sound in order and keeps only what is drawn of them.
public final class WaveformSketch: Sendable {
    /// What samples have to have. Half of the usual rates: loudness does not need more, and every
    /// sample is copied to the SDK.
    public static let samplesPerSecond = 8_000

    private let builder: FfiWaveformBuilder
    private let batchBytes: Int

    /// Whether a sound of this length is drawn at all. A longer one would be decoded for too long, for
    /// a drawing that nobody asked for.
    public static func isDrawn(lengthSeconds: Double) -> Bool {
        lengthSeconds * 1000 <= Double(waveformLimits().maxAheadDurationMs)
    }

    /// A wrong length only makes the drawing coarser.
    public init(lengthSeconds: Double) throws {
        let samples = (lengthSeconds * Double(Self.samplesPerSecond)).rounded()
        builder = try FfiWaveformBuilder(channels: 1, expectedFrames: UInt64(exactly: samples))
        batchBytes = Int(waveformLimits().maxBatchSamples) * MemoryLayout<Float>.size
    }

    /// The next samples of the one channel, as 32-bit floats in this device's byte order. Any number
    /// of them; what is left of a broken one at the end is dropped.
    public func add(_ samples: Data) throws {
        var rest = samples[...]
        while !rest.isEmpty {
            let batch = rest.prefix(batchBytes)
            rest = rest.dropFirst(batch.count)
            // The bytes need not lie where a number could.
            var numbers = [Float](repeating: 0, count: batch.count / MemoryLayout<Float>.size)
            _ = numbers.withUnsafeMutableBytes { batch.copyBytes(to: $0) }
            try builder.push(samples: numbers)
        }
    }

    /// Once, after the last sample.
    public func finish() throws -> FfiWaveform { try builder.finish() }
}

/// Bars of one width beside each other, as many as there is room for.
public struct WaveformBars: Equatable, Sendable {
    /// One for each bar, within the room.
    public let frames: [CGRect]

    private static let width: CGFloat = 2
    private static let gap: CGFloat = 2

    /// Without a waveform, and where the sound is silent, a bar is only as high as it is wide: a flat
    /// line.
    public init(_ waveform: FfiWaveform?, in room: CGSize) {
        let fitting = ((room.width + Self.gap) / (Self.width + Self.gap)).rounded(.down)
        let count = Int(min(max(fitting, 1), Self.most))
        let levels = (try? waveform?.bars(count: UInt32(count)))?.levels ?? []
        frames = (0..<count).map { index in
            let level = levels.indices.contains(index) ? levels[index] ?? 0 : 0
            let height = max(CGFloat(level) * room.height, Self.width)
            return CGRect(
                x: CGFloat(index) * (Self.width + Self.gap), y: (room.height - height) / 2,
                width: Self.width, height: height)
        }
    }

    /// The SDK knows no finer drawing.
    private static let most = CGFloat(waveformLimits().maxOutputBars)
}
