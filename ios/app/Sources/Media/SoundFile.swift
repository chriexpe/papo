//! A sound of a message as a file on this device: what this iPhone says about playing it, and its
//! drawing. The file goes with the last one who holds this.

import AVFoundation
import PapoFFI
import PapoModel

nonisolated final class SoundFile: Sendable {
    let asset: AVURLAsset
    private let file: AttachmentFile

    init(_ file: AttachmentFile) {
        self.file = file
        // Its length is drawn and a finger goes by it. Not every kind of file states it, so iOS may
        // have to look through all of it.
        asset = AVURLAsset(
            url: file.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    }

    deinit { file.remove() }

    /// How long it lasts, in seconds. Nil for one that this iPhone does not play, which only iOS can
    /// say: what it reads depends on its version and on what is in the file, not on the kind alone.
    func lengthSeconds() async -> Double? {
        guard let (isPlayable, length) = try? await asset.load(.isPlayable, .duration),
            isPlayable, length.isNumeric, length > .zero
        else { return nil }
        return length.seconds
    }

    /// Decodes all of it, which takes a moment. Cancelling the task stops it.
    @concurrent
    func waveform(lengthSeconds: Double) async throws -> FfiWaveform {
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw NotDecoded()
        }
        let samples = AVAssetReaderTrackOutput(track: track, outputSettings: Self.drawnSamples)
        let reader = try AVAssetReader(asset: asset)
        guard reader.canAdd(samples) else { throw NotDecoded() }
        reader.add(samples)
        guard reader.startReading() else { throw NotDecoded() }
        defer { reader.cancelReading() }

        let sketch = try WaveformSketch(lengthSeconds: lengthSeconds)
        while let next = samples.copyNextSampleBuffer() {
            try Task.checkCancellation()
            if let bytes = try next.dataBuffer?.dataBytes() { try sketch.add(bytes) }
        }
        // It also gives nothing more after something went wrong.
        guard reader.status == .completed else { throw NotDecoded() }
        return try sketch.finish()
    }

    private struct NotDecoded: Error {}

    /// What `WaveformSketch` takes.
    private static var drawnSamples: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: WaveformSketch.samplesPerSecond,
        ]
    }
}
