import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct MediaTrimTests {
    /// Runs `body` with a sound of ten seconds that can be cut at each of its samples.
    private func withSound(
        _ body: @MainActor (FfiSession, Composer, DraftAttachment, FfiTrimGrid) async throws -> Void
    ) async throws {
        try await withComposer { _, session, composer in
            let file = try await composer.attached("bell.wav", .wav(seconds: 10))
            guard case .sound(let grid) = await composer.cutting(of: file) else {
                throw NeverHappened(line: #line)
            }
            try await body(session, composer, file, grid)
        }
    }

    private func range(_ start: UInt64, _ end: UInt64) -> FfiTrimRange {
        FfiTrimRange(startUs: start * 1_000_000, endUs: end * 1_000_000)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFingerTakesTheNearerHandleOrThePlayhead() async throws {
        try await withSound { _, _, _, grid in
            let trim = MediaTrim(grid: grid, kept: range(2, 8))
            #expect(trim.keptShares.lowerBound.rounded(2) == 0.2)
            #expect(trim.keptShares.upperBound.rounded(2) == 0.8)
            #expect(trim.handle(at: 0.22, reach: 0.05) == .start)
            #expect(trim.handle(at: 0.78, reach: 0.05) == .end)
            #expect(trim.handle(at: 0.5, reach: 0.05) == nil)
            trim.movePlayhead(toShare: 0.5)
            #expect(trim.playheadUs == 5_000_000 && trim.kept == range(2, 8))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aHandleStopsAtAPlayheadThatIsNear() async throws {
        try await withSound { _, _, _, grid in
            let trim = MediaTrim(grid: grid, kept: nil)
            trim.movePlayhead(toShare: 0.4)
            #expect(trim.move(.start, toShare: 0.42, reach: 0.03))
            #expect(trim.kept == range(4, 10))
            #expect(!trim.move(.start, toShare: 0.5, reach: 0.03))
            #expect(trim.kept == range(5, 10))
            // They never cross.
            trim.move(.end, toShare: 0.1, reach: 0)
            #expect(trim.kept.startUs == 5_000_000 && trim.kept.lengthUs == 500_000)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aTypedTimeCountsWhenItIsOne() async throws {
        try await withSound { _, _, _, grid in
            let trim = MediaTrim(grid: grid, kept: nil)
            #expect(trim.cut == nil)
            trim.set(.start, typed: "1,5")
            trim.set(.end, typed: "0:09")
            #expect(trim.cut == FfiTrimRange(startUs: 1_500_000, endUs: 9_000_000))
            trim.set(.end, typed: "bread")
            #expect(trim.kept.endUs == 9_000_000)
            #expect(trim.estimatedBytes(of: 1_000) == 750)
            trim.step(.start, back: true)
            #expect(trim.kept.startUs == 1_400_000)
            trim.reset()
            #expect(trim.cut == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyWhatIsKeptIsPlayed() async throws {
        try await withSound { _, _, _, grid in
            let trim = MediaTrim(grid: grid, kept: range(2, 8))
            #expect(trim.played == 2...8)
            trim.follow(playerSeconds: 5)
            #expect(trim.playheadUs == 5_000_000 && trim.played == 5...8)
            // A player may tell of a place a little later than where it was to end.
            trim.follow(playerSeconds: 8.02)
            #expect(trim.playheadUs == 8_000_000 && trim.played == 2...8)
            trim.rewind()
            #expect(trim.playheadUs == 2_000_000)
            trim.follow(playerSeconds: .nan)
            #expect(trim.playheadUs == 2_000_000)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSoundGoesCutAndCanBeCutOtherwiseUntilThen() async throws {
        try await withSound { session, composer, file, grid in
            var options = file.options
            options.kept = range(2, 4)
            composer.apply(options, to: file)
            #expect(MediaTrim(grid: grid, kept: file.options.kept).kept == range(2, 4))
            options.kept = range(2, 5)
            composer.apply(options, to: file)
            let size = UInt64(Data.wav(seconds: 3).count)
            try await eventually { file.preparation == .done(sizeBytes: size) }
            let sent = try #require(await composer.sentFiles(in: session).first)
            #expect(sent.sizeBytes == Int64(size))
        }
    }
}

extension Double {
    fileprivate func rounded(_ places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}

extension Data {
    /// Silence, uncompressed: 8000 samples of 16 bits a second.
    fileprivate static func wav(seconds: Int) -> Data {
        let rate: UInt32 = 8_000
        let samples = Data(count: seconds * Int(rate) * 2)
        let format =
            number(UInt16(1)) + number(UInt16(1)) + number(rate) + number(rate * 2)
            + number(UInt16(2)) + number(UInt16(16))
        let parts = part("fmt ", format) + part("data", samples)
        return Data("RIFF".utf8) + number(UInt32(parts.count + 4)) + Data("WAVE".utf8) + parts
    }

    private static func part(_ name: String, _ content: Data) -> Data {
        Data(name.utf8) + number(UInt32(content.count)) + content
    }

    private static func number(_ value: some FixedWidthInteger) -> Data {
        Swift.withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }
}
