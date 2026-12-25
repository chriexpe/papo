import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct WaveformTests {
    /// Samples of one loudness, as the app's decoder gives them.
    private func samples(_ level: Float, count: Int) -> Data {
        [Float](repeating: level, count: count).withUnsafeBytes { Data($0) }
    }

    /// One second at full loudness, one of silence.
    private func half() throws -> FfiWaveform {
        let sketch = try WaveformSketch(lengthSeconds: 2)
        try sketch.add(samples(1, count: WaveformSketch.samplesPerSecond))
        try sketch.add(samples(0, count: WaveformSketch.samplesPerSecond))
        return try sketch.finish()
    }

    @Test func aBarIsAsHighAsItsStretchIsLoud() throws {
        let bars = WaveformBars(try half(), in: CGSize(width: 38, height: 48)).frames
        #expect(bars.count == 10)
        #expect(bars[0] == CGRect(x: 0, y: 0, width: 2, height: 48))
        // Silence is a line in the middle.
        #expect(bars[9] == CGRect(x: 36, y: 23, width: 2, height: 2))
    }

    @Test func withoutAWaveformTheBarsAreAFlatLine() {
        let bars = WaveformBars(nil, in: CGSize(width: 38, height: 48)).frames
        #expect(bars.count == 10)
        #expect(bars.allSatisfy { $0.height == 2 && $0.minY == 23 })
    }

    /// A row is measured before it has a width, and the SDK draws no more than its limit.
    @Test func anyWidthGetsBars() throws {
        let half = try half()
        #expect(WaveformBars(half, in: .zero).frames.count == 1)
        let wide = WaveformBars(half, in: CGSize(width: CGFloat.infinity, height: 48))
        #expect(wide.frames.count == Int(waveformLimits().maxOutputBars))
        #expect(wide.frames[0].height == 48)
    }

    /// Apple's decoder decides how many samples come at once, and where their bytes lie.
    @Test func howTheSamplesAreCutMakesNoDifference() throws {
        let all = samples(1, count: 200_001) + samples(0, count: 200_001)
        let whole = try WaveformSketch(lengthSeconds: 50)
        try whole.add(all)
        let inPieces = try WaveformSketch(lengthSeconds: 50)
        var rest = all[...]
        while !rest.isEmpty {
            try inPieces.add(rest.prefix(12_340))
            rest = rest.dropFirst(12_340)
        }
        let levels = try whole.finish().bars(count: 64).levels
        #expect(levels.first == 1 && levels.last == 0)
        let others = try inPieces.finish().bars(count: 64).levels
        #expect(others == levels)
    }

    @Test func aSoundOfMoreThanTenMinutesIsNotDrawn() {
        #expect(WaveformSketch.isDrawn(lengthSeconds: 600))
        #expect(!WaveformSketch.isDrawn(lengthSeconds: 601))
    }
}
