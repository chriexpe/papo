//! How large a video is, by the few bytes of an MP4 or QuickTime film that say so. The server reads the
//! same ones, so the row of an unsent message is as high as it will be with the server's copy.

import Foundation
import PapoFFI

/// The first picture track's size, which like the server's says nothing of how the phone was held.
/// Unknown for any other kind of file, and for a size that the server does not believe.
///
/// `read` takes an offset and a length in bytes, and gives fewer only at the end of the file.
func videoSize(
    lengthBytes: UInt64, read: @escaping (UInt64, UInt32) throws -> Data
) throws -> FfiMediaSize {
    var boxes = VideoBoxes(read: read)
    let file = 0..<lengthBytes
    guard try boxes.first(in: file)?.kind == "ftyp" else { return .unknown }
    for movie in try boxes.all("moov", in: file) {
        for track in try boxes.all("trak", in: movie) {
            for header in try boxes.all("tkhd", in: track) {
                // Sound has a track too, without a size.
                if let size = try boxes.size(in: header) { return size }
            }
        }
    }
    return .unknown
}

/// Such a file is made of boxes with a length and a name, some of which hold others.
private struct VideoBoxes {
    let read: (UInt64, UInt32) throws -> Data
    /// A broken file could go on without an end.
    private var boxesLeft = 1000

    init(read: @escaping (UInt64, UInt32) throws -> Data) {
        self.read = read
    }

    mutating func first(in place: Range<UInt64>) throws -> (kind: String, content: Range<UInt64>)? {
        guard boxesLeft > 0, place.upperBound - place.lowerBound >= 8 else { return nil }
        boxesLeft -= 1
        let head = try read(place.lowerBound, 16)
        guard head.count >= 8 else { return nil }
        var length = head.number(at: 0, bytes: 4)
        var headLength: UInt64 = 8
        if length == 0 {
            length = place.upperBound - place.lowerBound
        } else if length == 1, head.count == 16 {
            length = head.number(at: 8, bytes: 8)
            headLength = 16
        }
        guard length >= headLength, length <= place.upperBound - place.lowerBound else {
            return nil
        }
        let content = place.lowerBound + headLength..<place.lowerBound + length
        return (String(decoding: head.dropFirst(4).prefix(4), as: UTF8.self), content)
    }

    /// What the boxes of this kind hold.
    mutating func all(_ kind: String, in place: Range<UInt64>) throws -> [Range<UInt64>] {
        var found: [Range<UInt64>] = []
        var rest = place
        while let box = try first(in: rest) {
            if box.kind == kind { found.append(box.content) }
            rest = box.content.upperBound..<place.upperBound
        }
        return found
    }

    /// Nil unless a track's header has a size in whole pixels that a video can have.
    func size(in header: Range<UInt64>) throws -> FfiMediaSize? {
        let bytes = try read(header.lowerBound, 96)
        // Two versions: the later one has longer times in front of it.
        let start = bytes.first == 0 ? 76 : 88
        guard bytes.count >= start + 8, header.upperBound - header.lowerBound >= start + 8 else {
            return nil
        }
        let width = bytes.number(at: start, bytes: 4)
        let height = bytes.number(at: start + 4, bytes: 4)
        // Both count in parts of 65,536.
        guard width % 65536 == 0, height % 65536 == 0 else { return nil }
        return .video(width: width / 65536, height: height / 65536)
    }
}

extension FfiMediaSize {
    /// Nil for one that is broken or made up.
    fileprivate static func video(width: UInt64, height: UInt64) -> FfiMediaSize? {
        let longest: UInt64 = 16384
        guard 1...longest ~= width, 1...longest ~= height, width * height <= 100_000_000,
            width <= height * 10, height <= width * 10
        else { return nil }
        return .exact(widthPx: UInt32(width), heightPx: UInt32(height))
    }
}

extension Data {
    /// The most significant byte comes first.
    fileprivate func number(at offset: Int, bytes count: Int) -> UInt64 {
        dropFirst(offset).prefix(count).reduce(0) { $0 << 8 | UInt64($1) }
    }
}
