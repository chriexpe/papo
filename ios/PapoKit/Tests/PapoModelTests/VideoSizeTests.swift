import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// A box of such a file: its length, its name, and what it holds.
private func box(_ kind: String, _ content: Data = Data()) -> Data {
    big(UInt32(content.count + 8)) + Data(kind.utf8) + content
}

private func big<Number: FixedWidthInteger>(_ number: Number) -> Data {
    withUnsafeBytes(of: number.bigEndian) { Data($0) }
}

/// A track of this size in pixels, as the first or the later version of its header says it.
private func track(_ width: UInt32, _ height: UInt32, version: UInt8 = 0) -> Data {
    let before = Data([version]) + Data(count: version == 0 ? 75 : 87)
    return box("trak", box("tkhd", before + big(width << 16) + big(height << 16)) + box("mdia"))
}

private let sound = track(0, 0)
private let start = box("ftyp", Data("isom".utf8))

extension Data {
    /// The beginning of a video that nothing can play.
    static func film(width: UInt32, height: UInt32) -> Data {
        start + box("moov", track(width, height))
    }
}

private func size(of file: Data) throws -> FfiMediaSize {
    try videoSize(lengthBytes: UInt64(file.count)) { offset, count in
        file.dropFirst(Int(offset)).prefix(Int(count))
    }
}

@Suite struct VideoSizeTests {
    @Test func theFirstTrackWithPicturesTellsTheSize() throws {
        let movie = box("moov", box("mvhd", Data(count: 100)) + sound + track(1920, 1080))
        #expect(try size(of: start + movie) == .exact(widthPx: 1920, heightPx: 1080))
        let later = box("moov", track(640, 360, version: 1))
        #expect(try size(of: start + later) == .exact(widthPx: 640, heightPx: 360))
    }

    /// A phone writes the pictures first, and what describes them once it stops filming.
    @Test func theDescriptionCanFollowThePictures() throws {
        let movie = box("moov", track(1080, 1920))
        let pictures = box("mdat", Data(count: 5000))
        #expect(try size(of: start + pictures + movie) == .exact(widthPx: 1080, heightPx: 1920))
        // More than 4 GB need a longer number.
        let many = big(UInt32(1)) + Data("mdat".utf8) + big(UInt64(5016)) + Data(count: 5000)
        #expect(try size(of: start + many + movie) == .exact(widthPx: 1080, heightPx: 1920))
    }

    @Test func anythingElseHasNoSize() throws {
        #expect(try size(of: Data()) == .unknown)
        #expect(try size(of: Data("a film".utf8)) == .unknown)
        #expect(try size(of: Data(count: 100_000)) == .unknown)
        #expect(try size(of: start) == .unknown)
        #expect(try size(of: start + box("moov", sound)) == .unknown)
        // Not the start of a film, though the rest could be one.
        #expect(try size(of: box("moov", track(320, 180))) == .unknown)
    }

    @Test func aSizeThatNoVideoHasIsNotBelieved() throws {
        for (width, height) in [(5000, 100), (100, 5000), (20000, 9000), (12000, 12000)] {
            let movie = box("moov", track(UInt32(width), UInt32(height)))
            #expect(try size(of: start + movie) == .unknown)
        }
    }

    @Test func aFileThatEndsInTheMiddleHasNoSize() throws {
        let file = start + box("moov", track(320, 180))
        for length in [9, 20, 40, 100] { #expect(try size(of: file.prefix(length)) == .unknown) }
        // A box that is said to be longer than the file.
        #expect(try size(of: start + big(UInt32(900)) + Data("moov".utf8)) == .unknown)
    }
}
