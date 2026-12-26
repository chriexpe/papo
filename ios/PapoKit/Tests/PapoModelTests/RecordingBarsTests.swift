import Foundation
import Testing

@testable import PapoModel

@Suite struct RecordingBarsTests {
    private let room = CGSize(width: 14, height: 24)

    @Test func theNewestBarIsAtTheRight() {
        let bars = RecordingBars([0, -30], in: room).frames
        #expect(bars.map(\.minX) == [0, 4, 8, 12])
        #expect(bars.map(\.height) == [2, 2, 24, 12])
        #expect(bars.allSatisfy { $0.midY == 12 })
    }

    @Test func onlyTheLastOnesFit() {
        let bars = RecordingBars([0, 0, -127, -60, -127, -30], in: room).frames
        #expect(bars.map(\.height) == [2, 2, 2, 12])
    }

    @Test func whatIsLeftOfABarStaysEmptyAtTheLeft() {
        let bars = RecordingBars([], in: CGSize(width: 9, height: 24)).frames
        #expect(bars.map(\.minX) == [3, 7])
    }

    @Test func thereMayBeNoRoomAtAll() {
        #expect(RecordingBars([0], in: .zero).frames.isEmpty)
        #expect(RecordingBars([0], in: CGSize(width: 1, height: 24)).frames.isEmpty)
    }
}
